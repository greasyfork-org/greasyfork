require 'application_system_test_case'

class InstallTest < ApplicationSystemTestCase
  test 'installing a script' do
    script = scripts(:two)
    visit_install_page(script)
    assert_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } => 1 do
      click_on 'Install this script'
      click_on 'I already have a user script manager, let me install it!'
      assert_installed_script(script, "/scripts/#{script.id}/A%20Test%21.user.js")
    end

    visit_install_page(script)
    assert_no_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } do
      click_on 'Install this script'
      assert_installed_script(script, "/scripts/#{script.id}/A%20Test%21.user.js")
    end
  end

  test 'installing a script with antifeatures' do
    script = scripts(:antifeatures)
    visit_install_page(script)
    click_on 'Install this script'
    click_on 'I already have a user script manager, let me install it!'
    assert_content 'This script contains antifeatures'

    assert_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } => 1 do
      within '#preinstall-modal' do
        click_on 'Install this script'
      end
      assert_installed_script(script, "/scripts/#{script.id}/A%20Test%20with%20antifeatures%21.user.js")
    end
  end

  test 'installing a style as JS' do
    script = scripts(:style)
    visit_install_page(script)
    assert_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } => 1 do
      click_on 'Install this script'
      click_on 'I already have a user script manager, let me install it!'
      assert_installed_script(script, "/scripts/#{script.id}/CSS%20test.user.js")
    end

    visit_install_page(script)
    assert_no_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } do
      click_on 'Install this script'
      assert_installed_script(script, "/scripts/#{script.id}/CSS%20test.user.js")
    end
  end

  test 'installing a style with antifeatures as JS' do
    script = scripts(:style_antifeatures)
    visit_install_page(script)
    click_on 'Install this script'
    click_on 'I already have a user script manager, let me install it!'
    assert_content 'This script contains antifeatures'

    assert_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } => 1 do
      within '#preinstall-modal' do
        click_on 'Install this script'
      end
      assert_installed_script(script, "/scripts/#{script.id}/CSS%20test%20with%20antifeatures%21.user.js")
    end
  end

  test 'installing a style as CSS' do
    script = scripts(:style)
    visit_install_page(script)
    assert_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } => 1 do
      click_on 'Install as user style'
      click_on 'I already have a user style manager, let me install it!'
      assert_installed_script(script, "/scripts/#{script.id}/CSS%20test.user.css")
    end

    visit_install_page(script)
    assert_no_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } do
      click_on 'Install as user style'
      assert_installed_script(script, "/scripts/#{script.id}/CSS%20test.user.css")
    end
  end

  test 'installing a style with antifeatures as CSS' do
    script = scripts(:style_antifeatures)
    visit_install_page(script)
    click_on 'Install as user style'
    click_on 'I already have a user style manager, let me install it!'
    assert_content 'This script contains antifeatures'

    assert_difference -> { Script.connection.select_value('select count(*) from daily_install_counts') } => 1 do
      within '#preinstall-modal' do
        click_on 'Install this script'
      end
      assert_installed_script(script, "/scripts/#{script.id}/CSS%20test%20with%20antifeatures%21.user.css")
    end
  end

  private

  def visit_install_page(script)
    visit script_url(script, locale: :en)
    port = URI.parse(page.current_url).port
    all('a.install-link').each do |link|
      url = URI.parse(link[:href])
      url.scheme = 'http'
      url.port = port
      page.execute_script('arguments[0].href = arguments[1]', link, url.to_s)
    end
  end

  def assert_installed_script(script, path)
    assert_current_path path
    assert_text(path.end_with?('.css') ? '==UserStyle==' : '==UserScript==')
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    count = -> { Script.connection.select_value("SELECT COUNT(*) FROM daily_install_counts WHERE script_id = #{Script.connection.quote(script.id)}") }
    sleep 0.05 while count.call.zero? && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    assert_equal 1, count.call
  end
end
