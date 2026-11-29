require 'application_system_test_case'

class ConversationsTest < ApplicationSystemTestCase
  test 'starting a conversation' do
    user = User.first
    login_as(user, scope: :user)

    to_user = User.second
    visit new_user_conversation_url(user, locale: :en)
    fill_in 'User', with: "https://greasyfork.org/users/#{to_user.id}"
    fill_in 'Message', with: '1 2 3 4'
    assert_content 'PNG, GIF, JPEG, and WebP images and .txt, .log, and valid .json text files are allowed.'
    attach_file 'Add:', [Rails.public_path.join('images/blacklogo16.png'), Rails.root.join('test/fixtures/files/hamlet.txt')]
    assert_difference -> { Conversation.count } => 1, -> { Message.count } => 1 do
      click_on 'Create conversation'
      assert_content "Conversation with #{to_user.name}"
      assert_selector '.user-screenshots img', count: 1
      assert_selector '.user-text-attachments a[download]', text: 'hamlet.txt'
      assert_selector '.user-text-attachments a[href*="/proxy/"][href*="disposition=attachment"]'
    end

    assert_equal [user, to_user].sort, Conversation.last.users

    within '#post-reply' do
      fill_in 'Message', with: '5 6 7 8'
      attach_file 'Add:', Rails.root.join('test/fixtures/files/hamlet.txt')
    end
    assert_difference -> { Conversation.count } => 0, -> { Message.count } => 1 do
      click_on 'Post reply'
      assert_content '5 6 7 8'
      assert_selector '.user-text-attachments a[download]', text: 'hamlet.txt', count: 2
    end

    within "#message-#{Message.last.id}" do
      click_on 'Edit'
      within '.edit-comment-form' do
        within '.remove-attachment' do
          check 'Remove'
        end
        click_on 'Update message'
      end
    end
    assert_selector '.user-text-attachments a[download]', text: 'hamlet.txt', count: 1
  end

  test 'following conversation link when it already exists' do
    user = users(:geoff)
    login_as(user, scope: :user)

    to_user = users(:junior)
    visit user_url(to_user, locale: :en)
    click_on 'Send message'

    assert_content "Conversation with #{to_user.name}"
  end

  test 'starting a conversation when it already exists' do
    user = users(:geoff)
    login_as(user, scope: :user)

    to_user = users(:junior)
    visit new_user_conversation_url(user, locale: :en)
    fill_in 'User', with: "https://greasyfork.org/users/#{to_user.id}"

    fill_in 'Message', with: '1 2 3 4'
    attach_file 'Add:', Rails.root.join('test/fixtures/files/hamlet.txt')
    assert_difference -> { Conversation.count } => 0, -> { Message.count } => 1 do
      click_on 'Create conversation'
      assert_content "Conversation with #{to_user.name}"
      assert_selector '.user-text-attachments a[download]', text: 'hamlet.txt'
    end

    visit new_user_conversation_url(user, locale: :en)
    fill_in 'User', with: "https://greasyfork.org/users/#{to_user.id}"
    fill_in 'Message', with: 'no attachments'
    assert_difference -> { Message.count } => 1 do
      click_on 'Create conversation'
      assert_content 'no attachments'
    end
  end

  test 'invalid attachment when starting an existing conversation retains the new-message form' do
    user = users(:geoff)
    to_user = users(:junior)
    login_as(user, scope: :user)

    visit new_user_conversation_url(user, locale: :en)
    fill_in 'User', with: "https://greasyfork.org/users/#{to_user.id}"
    fill_in 'Message', with: 'new message'
    attach_file 'Add:', Rails.root.join('app/javascript/attachments.js')

    assert_no_difference -> { Message.count } do
      click_on 'Create conversation'
      assert_content 'must be a .txt or .log text file, or valid .json file.'
      assert_field 'User', with: "https://greasyfork.org/users/#{to_user.id}"
      assert_field 'Message', with: 'new message'
      assert_selector 'input[type=file]', count: 1
    end
  end

  test 'starting a conversation mentioning a user' do
    user = User.first
    login_as(user, scope: :user)

    to_user = User.second
    visit new_user_conversation_url(user, locale: :en)
    mentioned_user1 = users(:geoff)
    fill_in 'User', with: "https://greasyfork.org/users/#{to_user.id}"
    fill_in 'Message', with: 'Hey @Geoffrey'
    assert_difference -> { Conversation.count } => 1, -> { Message.count } => 1 do
      click_on 'Create conversation'
      assert_content "Conversation with #{to_user.name}"
    end
    assert_link '@Geoffrey', href: user_path(mentioned_user1, locale: :en)

    assert_equal [user, to_user].sort, Conversation.last.users

    mentioned_user2 = users(:consumer)
    fill_in 'Message', with: 'Hello @"Gordon J. Canada"'
    assert_difference -> { Conversation.count } => 0, -> { Message.count } => 1 do
      click_on 'Post reply'
      assert_link '@Gordon J. Canada', href: user_path(mentioned_user2, locale: :en)
    end
  end

  test 'failing validation posting a message' do
    user = users(:geoff)
    user.update!(preferred_markup: 'markdown')
    login_as(user, scope: :user)
    conversation = conversations(:geoff_and_junior)

    visit user_conversation_url(user, conversation, locale: :en)

    fill_in 'Message', with: 'a' * 100_001
    click_on 'Post reply'
    assert_content 'Message is too long'
  end

  test 'subscribing to a conversation' do
    user = users(:geoff)
    user.update!(preferred_markup: 'markdown')
    login_as(user, scope: :user)
    conversation = conversations(:geoff_and_junior)

    visit user_conversation_url(user, conversation, locale: :en)

    assert_difference -> { ConversationSubscription.count } => 1 do
      click_link 'Subscribe'
      assert_link 'Unsubscribe'
    end
    assert_difference -> { ConversationSubscription.count } => -1 do
      click_link 'Unsubscribe'
      assert_link 'Subscribe'
    end
  end

  test 'hitting rate limits' do
    user = User.first
    user.update!(created_at: 1.hour.ago)
    to_user = User.second
    User.where.not(id: [user.id, to_user.id]).limit(3).each do |other_user|
      Conversation.create!(starting_user: user, users: [user, other_user])
    end
    login_as(user, scope: :user)

    visit new_user_conversation_url(user, locale: :en)
    fill_in 'User', with: "https://greasyfork.org/users/#{to_user.id}"
    fill_in 'Message', with: '1 2 3 4'
    assert_no_difference -> { Conversation.count } do
      click_on 'Create conversation'
      assert_content "You've reached the limit for how many conversations you can start. Try again later."
    end
  end
end
