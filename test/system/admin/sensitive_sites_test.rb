require 'application_system_test_case'

class AdminSensitiveSitesTest < ApplicationSystemTestCase
  test 'adding a suggested site' do
    site_application = SiteApplication.create!(text: 'adult.com', domain_text: 'adult.com')
    [scripts(:one), scripts(:two)].each do |script|
      script.update_column(:sensitive, true)
      ScriptAppliesTo.create!(script:, site_application:)
    end
    login_as(users(:admin), scope: :user)

    visit admin_sensitive_sites_url
    within('#suggested-sites') { click_button 'Add' }

    assert_selector 'h1', text: 'adult.com'
    assert SensitiveSite.exists?(domain: 'adult.com')
  end

  test 'adding a site and bulk marking its scripts' do
    script = scripts(:example_com_application)
    login_as(users(:admin), scope: :user)

    visit new_admin_sensitive_site_url
    fill_in 'Domain', with: 'example.com'
    click_button 'Add'

    find("input[aria-label='Select all']").check
    assert_checked_field "script_#{script.id}"
    click_button 'Mark selected as adult content'

    assert_text '1 script marked as adult content.'
    assert script.reload.sensitive
  end
end
