require 'test_helper'

class DefunctSitesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def authenticity_token
    get help_allowed_markup_path(locale: :en)
    response.parsed_body.at_css('meta[name="csrf-token"]')['content']
  end

  test 'public listing and authenticated suggestions' do
    get defunct_sites_path(locale: :en)
    assert_response :success
    assert_select "form[action='#{defunct_sites_path(locale: :en)}']", count: 0
    assert_select 'a[href=?]', new_user_session_path(locale: :en, return_to: defunct_sites_path(locale: :en)), text: I18n.t('defunct_sites.sign_in_to_suggest')
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'example.com' } }
    assert_redirected_to new_user_session_path(locale: :en)

    sign_in users(:one)
    get defunct_sites_path(locale: :en)
    assert_response :success
    assert_select "form[action='#{defunct_sites_path(locale: :en)}'][method='post'] input[name='defunct_site[domain]']"
    assert_select 'a', text: I18n.t('defunct_sites.sign_in_to_suggest'), count: 0
    assert_select '.validation-errors', count: 0
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: ' Example.COM ' } }
    suggestion = DefunctSite.last
    assert_equal 'example.com', suggestion.domain
    assert_redirected_to defunct_sites_path(locale: :en)
    get defunct_sites_path(locale: :en)
    assert_response :success
    assert_select "li#defunct_site_#{suggestion.id}", text: /example\.com/
  end

  test 'invalid and duplicate domains are rejected' do
    sign_in users(:one)
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'https://' } }
    assert_response :unprocessable_content
    assert_select '.validation-errors p', text: I18n.t('common.error_preamble')
    assert_select '.validation-errors p', text: "Domain #{I18n.t('defunct_sites.invalid_domain')}"
    site = DefunctSite.suggest!('example.com', users(:one))
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'https://www.example.com/path' } }
    assert_response :unprocessable_content
    assert_select '.validation-errors p', text: "Domain #{I18n.t('defunct_sites.already_suggested')}"
    assert_select "li#defunct_site_#{site.id}"
    assert_select "form[action='#{defunct_sites_path(locale: :en)}'][method='post'] input[name='_method']", count: 0

    application = SiteApplication.create!(text: 'example.org', domain_text: 'example.org')
    ScriptAppliesTo.create!(script: scripts(:one), site_application: application)
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'example.org' } }
    assert_redirected_to defunct_sites_path(locale: :en)
    assert DefunctSite.exists?(domain: 'example.org')
  end

  test 'a URL is reduced to its registrable domain' do
    sign_in users(:one)
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: ' HTTPS://WWW.Example.com:8443/path?q=1#fragment ' } }
    defunct_site = DefunctSite.last
    assert_equal 'example.com', defunct_site.domain
    assert_redirected_to defunct_sites_path(locale: :en)
  end

  test 'a subdomain is reduced to its registrable domain' do
    sign_in users(:one)
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'WWW.Example.com' } }
    assert_equal 'example.com', DefunctSite.last.domain
    assert_response :redirect
  end

  test 'internationalized URLs match scripts indexed by their ASCII domain' do
    application = SiteApplication.create!(text: 'xn--bcher-kva.com', domain_text: 'xn--bcher-kva.com')
    ScriptAppliesTo.create!(script: scripts(:one), site_application: application)
    sign_in users(:one)
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'https://www.bücher.com/日本' } }
    defunct_site = DefunctSite.last
    assert_equal 'xn--bcher-kva.com', defunct_site.domain
    assert_redirected_to defunct_sites_path(locale: :en)
  end

  test 'a domain without an active script cannot be suggested' do
    sign_in users(:one)
    assert_no_difference 'DefunctSite.count' do
      post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'example.org' } }
    end
    assert_response :unprocessable_content
    assert_select '.validation-errors p', text: "Domain #{I18n.t('defunct_sites.no_scripts')}"
  end

  test 'only administrators can review a suggestion' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    sign_in users(:mod)
    post accept_defunct_site_path(suggestion, locale: :en), params: { authenticity_token: }
    assert_response :forbidden
    assert suggestion.reload.pending?
    sign_out users(:mod)
    sign_in users(:admin)
    post reject_defunct_site_path(suggestion, locale: :en), params: { authenticity_token: }
    assert_redirected_to defunct_sites_path(locale: :en)
    assert suggestion.reload.rejected?
  end

  test 'accepted sites show only the domain to non-administrators' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    suggestion.review!('accepted', users(:admin))
    get defunct_sites_path(locale: :en)
    assert_select "#defunct_site_#{suggestion.id} > .defunct-site-heading > strong", text: 'example.com'
    assert_select "#defunct_site_#{suggestion.id} a, #defunct_site_#{suggestion.id} form, #defunct_site_#{suggestion.id} p", count: 0
    sign_in users(:one)
    get defunct_sites_path(locale: :en)
    assert_response :success
    assert_select "#defunct_site_#{suggestion.id} a, #defunct_site_#{suggestion.id} form, #defunct_site_#{suggestion.id} p", count: 0
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'https://' } }
    assert_response :unprocessable_content
    assert_select "#defunct_site_#{suggestion.id} a, #defunct_site_#{suggestion.id} form, #defunct_site_#{suggestion.id} p", count: 0
    sign_out users(:one)
    sign_in users(:mod)
    get defunct_sites_path(locale: :en)
    assert_select "#defunct_site_#{suggestion.id} a, #defunct_site_#{suggestion.id} form, #defunct_site_#{suggestion.id} p", count: 0
  end

  test 'administrators see distinct active script counts for accepted sites' do
    script = scripts(:example_com_application)
    ScriptAppliesTo.create!(script:, site_application: site_applications(:example_com_application), tld_extra: true)
    ScriptAppliesTo.create!(script: scripts(:unlisted), site_application: site_applications(:example_com_application))
    scripts(:two).update_columns(sensitive: true)
    ScriptAppliesTo.create!(script: scripts(:two), site_application: site_applications(:example_com_application))
    scripts(:three).update_columns(delete_type: Script.delete_types.fetch('keep'))
    ScriptAppliesTo.create!(script: scripts(:three), site_application: site_applications(:example_com_application))
    other_application = SiteApplication.create!(text: 'example.org', domain_text: 'example.org')
    ScriptAppliesTo.create!(script: scripts(:two), site_application: other_application)
    first = DefunctSite.suggest!('example.com', users(:one))
    second = DefunctSite.suggest!('example.org', users(:one))
    first.review!('accepted', users(:admin))
    second.review!('accepted', users(:admin))
    empty = DefunctSite.create!(domain: 'empty.com', status: :accepted, reviewed_at: Time.current)

    sign_in users(:admin)
    get defunct_sites_path(locale: :en)
    assert_select "#defunct_site_#{first.id} a[href='#{by_site_scripts_path(site: first.domain, locale: :en)}']", text: 'Scripts (3)'
    assert_select "#defunct_site_#{second.id} a[href='#{by_site_scripts_path(site: second.domain, locale: :en)}']", text: 'Scripts (1)'
    assert_select "#defunct_site_#{empty.id} a[href='#{by_site_scripts_path(site: empty.domain, locale: :en)}']", text: 'Scripts (0)'
    assert_select "#defunct_site_#{first.id} form[action='#{reject_defunct_site_path(first, locale: :en)}']", count: 1
    assert_select "#defunct_site_#{first.id} > p, #defunct_site_#{first.id} h4, #defunct_site_#{first.id} ul", count: 0

    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'https://' } }
    assert_response :unprocessable_content
    assert_select "#defunct_site_#{first.id} a[href='#{by_site_scripts_path(site: first.domain, locale: :en)}']", text: 'Scripts (3)'
  end

  test 'index can filter to a site beyond the first page' do
    site = DefunctSite.suggest!('example.com', users(:one))
    site.review!('accepted', users(:admin))
    timestamp = 1.minute.from_now
    DefunctSite.insert_all!((1..50).map { |i| { domain: "a-site#{i}.com", created_at: timestamp, updated_at: timestamp } })

    get defunct_sites_path(locale: :en)
    assert_select "li#defunct_site_#{site.id}", count: 0
    get defunct_sites_path(locale: :en, page: 2)
    assert_select "li#defunct_site_#{site.id}", count: 1
    sign_in users(:one)
    get defunct_sites_path(locale: :en, site: site.domain)
    assert_response :success
    assert_select "li#defunct_site_#{site.id}", count: 1
    assert_select "#defunct_site_#{site.id} a", count: 0
    assert_select "a[href='#{defunct_sites_path(locale: :en)}']", text: I18n.t('defunct_sites.title')
    assert_select 'li[id^=defunct_site_]', count: 1
  end

  test 'index lists sites alphabetically within each status' do
    DefunctSite.statuses.each_key do |status|
      %w[zulu alpha middle].each do |prefix|
        DefunctSite.create!(domain: "#{prefix}-#{status}.com", status:, suggester: users(:one))
      end
    end

    get defunct_sites_path(locale: :en)
    DefunctSite.statuses.each_key do |status|
      domains = response.parsed_body.css("#defunct-sites-#{status} > ul > li > .defunct-site-heading > strong").map(&:text)
      assert_equal %w[alpha middle zulu].map { |prefix| "#{prefix}-#{status}.com" }, domains
    end
  end

  test 'pending site notice is shown only to administrators and reflects reviews' do
    first = DefunctSite.create!(domain: 'first.com', suggester: users(:one))
    second = DefunctSite.create!(domain: 'second.com', suggester: users(:one))
    DefunctSite.create!(domain: 'accepted.com', suggester: users(:one), status: :accepted, reviewed_at: Time.current)
    DefunctSite.create!(domain: 'rejected.com', suggester: users(:one), status: :rejected, reviewed_at: Time.current)
    title = 'Pending defunct sites'
    notice_path = defunct_sites_path(locale: :en, status: 'pending', anchor: 'defunct-sites-pending')

    get help_rules_path(locale: :en)
    assert_select "a[title='#{title}']", count: 0
    sign_in users(:one)
    get help_rules_path(locale: :en)
    assert_select "a[title='#{title}']", count: 0
    sign_out users(:one)
    sign_in users(:mod)
    get help_rules_path(locale: :en)
    assert_select "a[title='#{title}']", count: 0
    assert_select "#site-nav a[title='Reported']", count: 1
    sign_out users(:mod)
    sign_in users(:admin)
    get help_rules_path(locale: :en)
    assert_select "#site-nav a[title='#{title}'][href='#{notice_path}']", text: '[2]'
    assert_select "#mobile-nav a[title='#{title}'][href='#{notice_path}']", text: '[2]'
    assert_select "#site-nav a[title='Reported']", count: 1

    first.review!('rejected', users(:admin))
    get help_rules_path(locale: :en)
    assert_select "#site-nav a[title='#{title}']", text: '[1]'
    second.review!('rejected', users(:admin))
    get help_rules_path(locale: :en)
    assert_select "a[title='#{title}']", count: 0
  end

  test 'pending site notice also works for an administrator without the moderator role' do
    users(:admin).roles.delete(roles(:moderator))
    User.stubs(:moderator_ids).returns(Set.new([users(:mod).id]))
    DefunctSite.create!(domain: 'pending.com', suggester: users(:one))
    sign_in users(:admin)

    get help_rules_path(locale: :en)
    assert_select "#site-nav a[title='Pending defunct sites']", text: '[1]'
    assert_select "#mobile-nav a[title='Pending defunct sites']", text: '[1]'
    assert_select "#site-nav a[title='Reported']", count: 0
  end

  test 'pending filter reaches sites beyond the first unfiltered page' do
    site = DefunctSite.create!(domain: 'zulu.com', suggester: users(:one))
    timestamp = Time.current
    DefunctSite.insert_all!((1..50).map { |i| { domain: "a-site#{i}.com", status: DefunctSite.statuses[:accepted], created_at: timestamp, updated_at: timestamp } })
    sign_in users(:admin)

    get defunct_sites_path(locale: :en)
    assert_select "li#defunct_site_#{site.id}", count: 0
    get defunct_sites_path(locale: :en, status: 'pending')
    assert_select "li#defunct_site_#{site.id}", count: 1
    assert_select 'li[id^=defunct_site_]', count: 1
    assert_select "a[href='#{defunct_sites_path(locale: :en)}']", text: I18n.t('defunct_sites.title')
  end

  test 'index groups sites by status without suggestion or review dates' do
    suggested_at = Time.zone.local(2001, 2, 3, 10)
    reviewed_at = Time.zone.local(2002, 3, 4, 10)
    pending = DefunctSite.create!(domain: 'pending.com', suggester: users(:one), created_at: suggested_at)
    accepted = DefunctSite.create!(domain: 'accepted.com', suggester: users(:one), status: :accepted, created_at: suggested_at, reviewed_at:)
    rejected = DefunctSite.create!(domain: 'rejected.com', suggester: users(:one), status: :rejected, created_at: suggested_at, reviewed_at:)

    sign_in users(:admin)
    get defunct_sites_path(locale: :en)
    assert_response :success
    { pending:, accepted:, rejected: }.each do |status, site|
      assert_select "section#defunct-sites-#{status} h3", text: I18n.t("defunct_sites.status.#{status}")
      assert_select "section#defunct-sites-#{status} > p", text: I18n.t("defunct_sites.status_description.#{status}")
      assert_select "section#defunct-sites-#{status} li#defunct_site_#{site.id} > .defunct-site-heading > strong", text: site.domain
    end
    assert_select "#defunct_site_#{pending.id} .defunct-site-heading > form.inline-form", count: 2
    assert_select "#defunct_site_#{accepted.id} .defunct-site-heading > form.inline-form", count: 1
    assert_select "#defunct_site_#{rejected.id} .defunct-site-heading > form", count: 0
    assert_not_includes response.body, I18n.l(suggested_at, format: :short)
    assert_not_includes response.body, I18n.l(reviewed_at, format: :short)
  end

  test 'only administrators see review controls for pending sites' do
    site = DefunctSite.suggest!('example.com', users(:one))
    get defunct_sites_path(locale: :en)
    assert_select "form[action='#{accept_defunct_site_path(site, locale: :en)}']", count: 0
    assert_select "form[action='#{reject_defunct_site_path(site, locale: :en)}']", count: 0

    sign_in users(:admin)
    get defunct_sites_path(locale: :en)
    assert_select "form[action='#{accept_defunct_site_path(site, locale: :en)}']", count: 1
    assert_select "form[action='#{reject_defunct_site_path(site, locale: :en)}']", count: 1
    post defunct_sites_path(locale: :en), params: { authenticity_token:, defunct_site: { domain: 'https://' } }
    assert_response :unprocessable_content
    assert_select "form[action='#{accept_defunct_site_path(site, locale: :en)}']", count: 1
    assert_select "form[action='#{reject_defunct_site_path(site, locale: :en)}']", count: 1
    post reject_defunct_site_path(site, locale: :en), params: { authenticity_token: }
    get defunct_sites_path(locale: :en)
    assert_select "form[action='#{accept_defunct_site_path(site, locale: :en)}']", count: 0
    assert_select "form[action='#{reject_defunct_site_path(site, locale: :en)}']", count: 0
  end

  test 'only administrators can reject an accepted site' do
    site = DefunctSite.suggest!('example.com', users(:one))
    site.review!('accepted', users(:admin))

    sign_in users(:mod)
    post reject_defunct_site_path(site, locale: :en), params: { authenticity_token: }
    assert_response :forbidden
    assert site.reload.accepted?

    sign_out users(:mod)
    sign_in users(:admin)
    get defunct_sites_path(locale: :en)
    assert_select "form[action='#{reject_defunct_site_path(site, locale: :en)}']"
    assert_select "form[action='#{accept_defunct_site_path(site, locale: :en)}']", count: 0
    post reject_defunct_site_path(site, locale: :en), params: { authenticity_token: }
    assert_redirected_to defunct_sites_path(locale: :en)
    assert site.reload.rejected?
  end

  test 'administrators can reject a site after cleanup without restoring scripts' do
    site = DefunctSite.suggest!('example.com', users(:one))
    site.review!('accepted', users(:admin))
    site.update!(reviewed_at: 8.days.ago, cleanup_finished_at: Time.current)
    script = scripts(:example_com_application)
    deleted_at = 1.day.ago.change(usec: 0)
    script.update_columns(delete_type: Script.delete_types.fetch('keep'), deleted_at:)

    sign_in users(:admin)
    get defunct_sites_path(locale: :en)
    assert_select "form[action='#{reject_defunct_site_path(site, locale: :en)}']"
    post reject_defunct_site_path(site, locale: :en), params: { authenticity_token: }
    assert_redirected_to defunct_sites_path(locale: :en)
    assert site.reload.rejected?
    assert script.reload.deleted?
    assert_equal deleted_at, script.deleted_at
  end

  test 'administrator acceptance creates notifications visible to authors' do
    suggestion = DefunctSite.suggest!('example.com', users(:one))
    sign_in users(:admin)
    post accept_defunct_site_path(suggestion, locale: :en), params: { authenticity_token: }
    assert_redirected_to defunct_sites_path(locale: :en)
    assert suggestion.reload.accepted?
    post accept_defunct_site_path(suggestion, locale: :en), params: { authenticity_token: }
    assert_response :conflict
    assert_match 'This suggestion has already been reviewed.', response.body
    sign_out users(:admin)
    sign_in users(:one)
    get notifications_path(users(:one), locale: :en)
    assert_response :success
    assert_match 'example.com', response.body
    notification = suggestion.notifications.find_by!(user: users(:one))
    profile_path = user_path(users(:one), locale: :en, site: 'example.com')
    assert_select ".notification-type-defunct_site a[href='#{profile_path}']"
    get profile_path
    assert_response :success
    assert notification.reload.read?
    assert_select "#user-script-list li[data-script-id='#{scripts(:example_com_application).id}']", count: 1
    assert_select "#user-script-list li[data-script-id='#{scripts(:one).id}']", count: 0
    post accept_defunct_site_path(suggestion, locale: :en), params: { authenticity_token: }
    assert_response :forbidden
  end
end
