require 'application_system_test_case'

class BlockTest < ApplicationSystemTestCase
  test 'banned via disallowed url' do
    user = users(:junior)
    user.update!(created_at: 1.day.ago)
    login_as(user, scope: :user)
    visit new_script_version_url
    click_on "I've written a script and want to share it with others."
    code = <<~JS
      // ==UserScript==
      // @name A Test!
      // @description Unit test.
      // @version 1.1
      // @namespace http://greasyfork.local/users/1
      // @include https://example.com/*
      // @license MIT
      // ==/UserScript==
      location.href = "https://example.com/unique-test-value"
    JS
    fill_in 'Code', with: code
    assert_changes -> { user.reload.banned? }, from: false, to: true do
      click_on 'Post script'
      assert_content 'Your account has been banned.'
    end
  end

  test 'blocked with originating script' do
    login_as(users(:junior))
    visit new_script_version_url
    click_on "I've written a script and want to share it with others."
    code = <<~JS
      // ==UserScript==
      // @name A Test!
      // @description Unit test.
      // @version 1.1
      // @namespace http://greasyfork.local/users/1
      // @include *
      // @license MIT
      // ==/UserScript==
      some.unique[value]
    JS
    fill_in 'Code', with: code
    click_on 'Post script'
    assert_content 'This appears to be an unauthorized copy'
  end

  test 'not blocked when same author' do
    origin = scripts(:copy_origin)
    user = origin.users.first
    user.update!(otp_required_for_login: true)
    login_as(user, scope: :user)
    visit new_script_version_url
    code = <<~JS
      // ==UserScript==
      // @name A Test!
      // @description Unit test.
      // @version 1.1
      // @namespace http://greasyfork.local/users/1
      // @include *
      // @license MIT
      // ==/UserScript==
      some.unique[value]
    JS
    fill_in 'Code', with: code
    assert_difference -> { ScriptVersion.count } => 1 do
      click_on 'Post script'
      assert_on_script_tab('Info')
    end
  end

  test 'updating originating script' do
    origin = scripts(:copy_origin)
    login_as(origin.users.first, scope: :user)
    visit new_script_script_version_url(script_id: origin.id)
    code = <<~JS
      // ==UserScript==
      // @name A Test!
      // @description Unit test.
      // @version 1.1
      // @namespace http://greasyfork.local/users/1
      // @include *
      // @license MIT
      // ==/UserScript==
      some.unique[value]
    JS
    fill_in 'Code', with: code
    assert_difference -> { ScriptVersion.count } => 1 do
      click_on 'Post new version'
      assert_on_script_tab('Info')
    end
  end

  test 'review required for disallowed text' do
    user = users(:junior)
    login_as(user, scope: :user)
    visit new_script_version_url
    click_on "I've written a script and want to share it with others."
    code = <<~JS
      // ==UserScript==
      // @name badguytext
      // @description Unit test.
      // @version 1.1
      // @namespace http://greasyfork.local/users/1
      // @include *
      // @license MIT
      // ==/UserScript==
      location.href = "something"
    JS
    fill_in 'Code', with: code
    assert_difference -> { Script.count } => 1 do
      click_on 'Post script'
      assert_on_script_tab('Info')
    end
    assert_equal Report::REASON_OTHER, Script.last.reports.find_by!(auto_reporter: ScriptCheckingService::AUTO_REPORTER).reason
  end

  test 'review required for code' do
    stub_es(Script)
    user = users(:junior)
    user.update!(created_at: 1.day.ago)
    login_as(user, scope: :user)
    visit new_script_version_url
    click_on "I've written a script and want to share it with others."
    code = <<~JS
      // ==UserScript==
      // @name A Test!
      // @description Unit test.
      // @version 1.1
      // @namespace http://greasyfork.local/users/1
      // @include https://example.com/*
      // @license MIT
      // ==/UserScript==
      this.is.a.review = true
    JS
    fill_in 'Code', with: code
    assert_difference -> { Script.count } => 1 do
      click_on 'Post script'
      assert_on_script_tab('Info')
    end
    assert_equal Report::REASON_OTHER, Script.last.reports.find_by!(auto_reporter: ScriptCheckingService::AUTO_REPORTER).reason
  end
end
