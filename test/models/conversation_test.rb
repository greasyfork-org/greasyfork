require 'test_helper'

class ConversationTest < ActiveSupport::TestCase
  test 'conversation links use the user locale unless explicitly overridden' do
    conversation = conversations(:geoff_and_junior)
    user = users(:geoff)
    user.locale = locales(:french)
    message = conversation.messages.last

    assert_match %r{/fr/users/}, conversation.latest_url(user)
    assert_match %r{\A/fr/users/}, conversation.path_for_message(user, message)
    assert_match %r{\A/en/users/}, conversation.path_for_message(user, message, locale: 'en')
  end

  test 'latest url stays on the first page with exactly 50 messages' do
    conversation = conversations(:geoff_and_junior)
    messages = conversation.messages
    messages.stubs(:count).returns(50)
    conversation.stubs(:messages).returns(messages)

    assert_not_includes conversation.latest_url(users(:geoff), locale: 'en'), 'page='
  end

  test 'latest url uses the second page with 51 messages' do
    conversation = conversations(:geoff_and_junior)
    messages = conversation.messages
    messages.stubs(:count).returns(51)
    conversation.stubs(:messages).returns(messages)

    assert_includes conversation.latest_url(users(:geoff), locale: 'en'), 'page=2'
  end
end
