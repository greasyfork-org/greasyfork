require 'test_helper'

class DefunctSiteTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test 'domain and URL inputs normalize to the indexed registrable domain' do
    {
      'example.com' => 'example.com',
      ' WWW.Example.com ' => 'example.com',
      'https://www.example.com:8443/path?q=1#fragment' => 'example.com',
      'https://www.example.com/日本' => 'example.com',
      'example.com/path' => 'example.com',
      '//www.example.com/path' => 'example.com',
      'https://www.example.co.uk/path' => 'example.co.uk',
      'https://www.bücher.com/path' => 'xn--bcher-kva.com',
      'https://example.com@other.org/path' => 'other.org',
      'https://example.com./path' => 'example.com',
    }.each do |input, expected|
      site = DefunctSite.new(domain: input)
      assert site.valid?, input
      assert_equal expected, site.domain, input
    end
  end

  test 'malformed URLs and wildcard domains are rejected' do
    ['https://', 'http://[', 'https://example.com:invalid', 'https://*.example.com/path', '*.example.com', 'https://foo..example.com', 'mailto:user@example.com', '-example.com'].each do |input|
      site = DefunctSite.new(domain: input)
      assert_not site.valid?, input
      assert_includes site.errors[:domain], I18n.t('defunct_sites.invalid_domain'), input
    end
  end

  test 'a suggestion requires an active script for the domain' do
    assert_no_difference 'DefunctSite.count' do
      error = assert_raises(ActiveRecord::RecordInvalid) { DefunctSite.suggest!('example.org', users(:one)) }
      assert_includes error.record.errors[:domain], I18n.t('defunct_sites.no_scripts')
    end

    site_application = SiteApplication.create!(text: 'example.org', domain_text: 'example.org')
    script = scripts(:two)
    ScriptAppliesTo.create!(script:, site_application:)
    script.update_columns(delete_type: Script.delete_types.fetch('keep'))
    assert_no_difference 'DefunctSite.count' do
      assert_raises(ActiveRecord::RecordInvalid) { DefunctSite.suggest!('example.org', users(:one)) }
    end

    script.update_columns(delete_type: nil)
    assert DefunctSite.suggest!('example.org', users(:one)).pending?
  end

  test 'rejected domains can be suggested again after one year' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    assert_equal users(:one), suggestion.suggester
    assert_includes users(:one).suggested_defunct_sites, suggestion
    suggestion.review!('rejected', users(:admin))
    assert_raises(ActiveRecord::RecordInvalid) { DefunctSite.suggest!('https://www.example.com/path', users(:one)) }
    travel_to suggestion.reviewed_at + 1.year, with_usec: true do
      resubmission = DefunctSite.suggest!('https://www.example.com/another', users(:geoff))
      assert_equal suggestion.id, resubmission.id
      assert resubmission.pending?
      assert_equal users(:geoff), resubmission.suggester
      assert_nil resubmission.reviewer
      assert_nil resubmission.reviewed_at
      assert_nil resubmission.cleanup_finished_at
      assert_equal Time.current, resubmission.created_at
    end
    assert_equal 1, DefunctSite.count
  end

  test 'review is final' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    suggestion.review!('rejected', users(:admin))
    assert_raises(ActiveRecord::RecordInvalid) { suggestion.review!('accepted', users(:admin)) }
  end

  test 'deleting a suggester retains the site' do
    suggester = users(:geoff)
    site = DefunctSite.suggest!('example.com', suggester)
    suggester.destroy!
    assert_nil site.reload.suggester
  end

  test 'accepted domains cannot be suggested again' do
    site = DefunctSite.suggest!('example.com', users(:one))
    site.review!('accepted', users(:admin))
    travel 2.years do
      assert_raises(ActiveRecord::RecordInvalid) { DefunctSite.suggest!('example.com', users(:geoff)) }
    end
    assert site.reload.accepted?
  end

  test 'resubmission leaves a rejected site unchanged when no active script remains' do
    site = DefunctSite.suggest!('example.com', users(:one))
    site.review!('rejected', users(:admin))
    scripts(:example_com_application).update_columns(delete_type: Script.delete_types.fetch('keep'))
    travel_to site.reviewed_at + 1.year, with_usec: true do
      assert_raises(ActiveRecord::RecordInvalid) { DefunctSite.suggest!('example.com', users(:geoff)) }
    end
    assert site.reload.rejected?
    assert_equal users(:one), site.suggester
    assert_equal users(:admin), site.reviewer
  end

  test 'acceptance notifies each author once even with multiple scripts' do
    other_script = scripts(:two)
    ScriptAppliesTo.create!(script: other_script, site_application: site_applications(:example_com_application))
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    assert_difference -> { Notification.count }, 2 do
      assert_enqueued_emails 2 do
        assert_enqueued_email_with DefunctSiteMailer, :notify, args: [suggestion, users(:one), :en] do
          assert_enqueued_email_with DefunctSiteMailer, :notify, args: [suggestion, users(:geoff), :en] do
            suggestion.review!('accepted', users(:admin))
          end
        end
      end
    end
    assert_equal [users(:one).id, users(:geoff).id].sort, suggestion.notifications.pluck(:user_id).sort
    [users(:one), users(:geoff)].each do |user|
      notification = suggestion.notifications.find_by!(user:)
      profile_path = Rails.application.routes.url_helpers.user_path(user, locale: :en, site: 'example.com')
      assert_equal profile_path, notification.path(locale: :en)
      email = DefunctSiteMailer.notify(suggestion, user, :en)
      assert_match 'example.com', email.body.decoded
      assert_includes email.body.decoded, 'Greasy Fork'
      assert_includes email.body.decoded, profile_path
      assert_not_includes email.body.decoded, '/defunct_sites'
    end
    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_emails { assert_raises(ActiveRecord::RecordInvalid) { suggestion.review!('accepted', users(:admin)) } }
    end
  end

  test 'acceptance respects notification settings' do
    UserNotificationSetting.update_delivery_types_for_user(users(:one), Notification::NOTIFICATION_TYPE_DEFUNCT_SITE, [:on_site])
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    assert_difference -> { Notification.count }, 1 do
      assert_no_enqueued_emails { suggestion.review!('accepted', users(:admin)) }
    end
  end

  test 'defunct site email lists only the recipients active matching scripts and the contact page' do
    recipient = users(:one)
    other_user = users(:geoff)
    application = site_applications(:example_com_application)
    primary = scripts(:example_com_application)
    unlisted = scripts(:unlisted)
    other_script = scripts(:two)
    deleted = scripts(:three)
    other_script.authors.where(user: recipient).delete_all
    other_script.localized_attributes.create!(attribute_key: 'name', attribute_value: 'Nom <francais>', attribute_default: false, locale: locales(:french), value_markup: 'text')
    deleted.update_columns(delete_type: Script.delete_types.fetch('keep'))
    [unlisted, other_script, deleted].each do |script|
      ScriptAppliesTo.create!(script:, site_application: application)
    end
    ScriptAppliesTo.create!(script: primary, site_application: application, tld_extra: true)
    site = DefunctSite.create!(domain: 'example.com', status: :accepted, reviewed_at: Time.current)
    paths = Rails.application.routes.url_helpers

    email = DefunctSiteMailer.notify(site, recipient, :en)
    assert_equal 'text/html', email.mime_type
    body = email.body.decoded
    document = Nokogiri::HTML(body)
    [primary, unlisted].each do |script|
      path = paths.script_path(script, locale: :en)
      links = document.css('li a').select { |link| URI.parse(link['href']).path == path }
      assert_equal 1, links.size
      assert_equal script.name(:en), links.first.text
    end
    [other_script, deleted, scripts(:one)].each do |script|
      assert_not_includes body, paths.script_path(script, locale: :en)
    end
    assert_includes body, paths.user_path(recipient, locale: :en, site: site.domain)
    contact = document.css('a').find { |link| URI.parse(link['href']).path == paths.help_contact_path(locale: :en) }
    assert_equal 'contact an administrator', contact&.text
    assert_match(/disagree.*contact an administrator/i, document.text)
    preferences = document.css('a').find { |link| URI.parse(link['href']).path == paths.notification_settings_user_path(recipient, locale: :en) }
    assert_equal 'Manage your notification preferences.', preferences&.text
    unsubscribe_url = URI.parse(email['List-Unsubscribe'].value.delete_prefix('<').delete_suffix('>'))
    token = unsubscribe_url.path.split('/').last
    assert_equal paths.one_click_unsubscribe_path(token:), unsubscribe_url.path
    assert_equal recipient, User.find_by_token_for(:one_click_unsubscribe, token)
    assert_equal 'List-Unsubscribe=One-Click', email['List-Unsubscribe-Post'].value

    other_body = DefunctSiteMailer.notify(site, other_user, :fr).body.decoded
    other_document = Nokogiri::HTML(other_body)
    other_link = other_document.css('li a').find { |link| URI.parse(link['href']).path == paths.script_path(other_script, locale: :fr) }
    assert_equal 'Nom <francais>', other_link&.text
    assert_includes other_body, 'Nom &lt;francais&gt;'
    assert_includes other_body, paths.script_path(other_script, locale: :fr)
    assert_not_includes other_body, paths.script_path(unlisted, locale: :fr)
    assert_not_includes other_body, paths.script_path(primary, locale: :fr)
    assert_includes other_body, paths.help_contact_path(locale: :fr)
  end

  test 'defunct site email handles scripts removed before delivery' do
    site = DefunctSite.create!(domain: 'example.org', status: :accepted, reviewed_at: Time.current)

    body = DefunctSiteMailer.notify(site, users(:one), :en).body.decoded
    assert_empty Nokogiri::HTML(body).css('li a')
    assert_includes body, Rails.application.routes.url_helpers.help_contact_path(locale: :en)
  end

  test 'acceptance inherits existing script warning preferences until explicitly changed' do
    UserNotificationSetting.update_delivery_types_for_user(users(:one), Notification::NOTIFICATION_TYPE_CONSECUTIVE_BAD_RATINGS, [])
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_emails { suggestion.review!('accepted', users(:admin)) }
    end
  end

  test 'rejection does not notify authors' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_emails { suggestion.review!('rejected', users(:admin)) }
    end
  end

  test 'rejecting an accepted site does not notify authors or change scripts' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    suggestion.review!('accepted', users(:admin))
    script = scripts(:example_com_application)
    original_state = script.attributes.slice('delete_type', 'deleted_at', 'delete_reason')

    assert_no_difference -> { Notification.count } do
      assert_no_enqueued_emails { suggestion.review!('rejected', users(:admin)) }
    end
    assert suggestion.reload.rejected?
    assert_equal users(:admin), suggestion.reviewer
    assert_equal original_state, script.reload.attributes.slice('delete_type', 'deleted_at', 'delete_reason')
    assert_raises(ActiveRecord::RecordInvalid) { DefunctSite.suggest!('example.com', users(:one)) }
  end

  test 'new versions cannot target accepted domains' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    suggestion.review!('accepted', users(:admin))
    version = ScriptVersion.new(script: scripts(:one), code: "// ==UserScript==\n// @match https://www.example.com/*\n// ==/UserScript==\nalert(1);")
    version.valid?
    assert_includes version.errors[:code], I18n.t('defunct_sites.script_invalid', domains: 'example.com')
    version.code = "// ==UserScript==\n// @match https://example.org/*\n// ==/UserScript==\nalert(1);"
    version.valid?
    assert_not_includes version.errors[:code], I18n.t('defunct_sites.script_invalid', domains: 'example.com')
    version.code = "// ==UserScript==\n// @match https://example.com/*\n// ==/UserScript==\nalert(1);"
    suggestion.review!('rejected', users(:admin))
    version.valid?
    assert_not_includes version.errors[:code], I18n.t('defunct_sites.script_invalid', domains: 'example.com')
  end
end
