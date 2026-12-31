require 'test_helper'

class SensitiveSitesControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @script = scripts(:example_com_application)
    @sensitive_site = SensitiveSite.create!(domain: 'example.com')
  end

  def authenticity_token
    get help_allowed_markup_path(locale: :en)
    response.parsed_body.at_css('meta[name="csrf-token"]')['content']
  end

  test 'moderators are denied everything' do
    sign_in users(:mod)

    [admin_sensitive_sites_path(locale: :en), new_admin_sensitive_site_path(locale: :en), admin_sensitive_site_path(@sensitive_site, locale: :en)].each do |path|
      get path
      assert_response :forbidden, path
    end

    assert_no_difference -> { SensitiveSite.count } do
      post admin_sensitive_sites_path(locale: :en), params: { authenticity_token:, sensitive_site: { domain: 'example.org' } }
      assert_response :forbidden

      delete admin_sensitive_site_path(@sensitive_site, locale: :en), params: { authenticity_token: }
      assert_response :forbidden
    end

    post mark_sensitive_admin_sensitive_site_path(@sensitive_site, locale: :en), params: { authenticity_token:, script_ids: [@script.id] }
    assert_response :forbidden
    assert_not @script.reload.sensitive
  end

  test 'administrators add a normalized domain and delete it' do
    sign_in users(:admin)

    post admin_sensitive_sites_path(locale: :en), params: { authenticity_token:, sensitive_site: { domain: ' Example.ORG ' } }
    sensitive_site = SensitiveSite.find_by!(domain: 'example.org')
    assert_redirected_to admin_sensitive_site_path(sensitive_site, locale: :en)

    assert_difference -> { SensitiveSite.count }, -1 do
      delete admin_sensitive_site_path(sensitive_site, locale: :en), params: { authenticity_token: }
    end
  end

  test 'domains that could never match are rejected' do
    sign_in users(:admin)

    ['www.example.org', 'https://example.org', 'example.org/path', '*.example.org', 'example', 'EXAMPLE.com'].each do |domain|
      assert_no_difference -> { SensitiveSite.count }, domain do
        post admin_sensitive_sites_path(locale: :en), params: { authenticity_token:, sensitive_site: { domain: } }
      end
      assert_response :unprocessable_content
    end
  end

  test 'suggests domains whose scripts are mostly marked as sensitive' do
    add_script = lambda do |script_name, domain, sensitive: false, tld_extra: false|
      script = scripts(script_name)
      script.update_column(:sensitive, sensitive)
      site_application = SiteApplication.find_or_create_by!(text: domain, domain_text: domain)
      ScriptAppliesTo.create!(script:, site_application:, tld_extra:)
    end
    add_script.call(:one, 'adult.com', sensitive: true)
    add_script.call(:two, 'adult.com', sensitive: true)
    add_script.call(:three, 'adult.com')
    add_script.call(:one, 'general.com', sensitive: true)
    add_script.call(:two, 'general.com', sensitive: true)
    [:three, :with_namespace, :url_sync_script].each { |name| add_script.call(name, 'general.com') }
    add_script.call(:one, 'single.com', sensitive: true)
    add_script.call(:one, 'adult.net', sensitive: true, tld_extra: true)
    add_script.call(:two, 'adult.net', sensitive: true, tld_extra: true)
    add_script.call(:one, 'example.com', sensitive: true)
    add_script.call(:two, 'example.com', sensitive: true)

    assert_equal [SensitiveSite::Suggestion.new(domain: 'adult.com', sensitive_count: 2, total_count: 3)], SensitiveSite.suggestions
  end

  test 'lists and bulk marks unmarked scripts' do
    other_script = scripts(:one)
    sign_in users(:admin)

    get admin_sensitive_sites_path(locale: :en)
    assert_select 'td a', text: '1'

    get admin_sensitive_site_path(@sensitive_site, locale: :en)
    assert_select "input[name='script_ids[]'][value='#{@script.id}']"

    assert_difference -> { ModeratorAction.action_taken_mark_adult.count }, 1 do
      post mark_sensitive_admin_sensitive_site_path(@sensitive_site, locale: :en), params: { authenticity_token:, script_ids: [@script.id, other_script.id] }
    end

    assert @script.reload.sensitive
    assert_equal users(:admin), @script.marked_adult_by_user
    assert_not other_script.reload.sensitive, 'scripts not matching the site must not be marked'

    get admin_sensitive_site_path(@sensitive_site, locale: :en)
    assert_select "input[name='script_ids[]']", count: 0
  end
end
