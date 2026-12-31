require 'application_system_test_case'

class AttachmentsTest < ApplicationSystemTestCase
  setup do
    users(:one).update!(otp_required_for_login: true)
  end

  test 'adding and removing attachments' do
    user = users(:one)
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
      var foo = 1;
    JS
    fill_in 'Code', with: code
    attach_file 'Add:', [Rails.public_path.join('images/blacklogo16.png'), Rails.public_path.join('images/blacklogo32.png')]
    click_on 'Post script'
    assert_selector 'h2', text: 'A Test!'
    assert_includes(Script.last.users, user)
    assert_selector '.user-screenshots img', count: 2
    visit "#{current_path}?locale=en&page_param=attachment-test"
    assert_no_selector '.user-screenshots a[href*="locale="]'
    assert_no_selector '.user-screenshots a[href*="page_param="]'
    assert_no_selector '.user-screenshots img[src*="locale="]'
    assert_no_selector '.user-screenshots img[src*="page_param="]'

    click_on 'Update'
    visit "#{current_path}?locale=en&page_param=attachment-test"
    assert_no_selector '.remove-attachments a[href*="locale="]'
    assert_no_selector '.remove-attachments a[href*="page_param="]'
    assert_no_selector '.remove-attachments img[src*="locale="]'
    assert_no_selector '.remove-attachments img[src*="page_param="]'
    within '.remove-attachment-selecter', match: :first do
      check 'Remove'
    end
    attach_file 'Add:', [Rails.public_path.join('images/blacklogo128.png')]
    click_on 'Post new version'

    assert_selector ".user-screenshots img[src*='blacklogo32.png']"
    assert_selector ".user-screenshots img[src*='blacklogo128.png']"
  end
end
