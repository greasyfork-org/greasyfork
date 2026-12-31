require 'test_helper'

class UserTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    EmailAddress.stubs(:valid?).returns(true)
  end

  test 'preferred locale must be available in the site UI' do
    user = users(:one)
    user.locale = locales(:zulu)
    assert_not user.valid?
    assert_includes user.errors, :locale

    user.locale = locales(:portuguese)
    assert user.valid?, user.errors.full_messages.inspect
    user.locale = nil
    assert user.valid?, user.errors.full_messages.inspect
  end

  test 'an unchanged unsupported locale is invalid' do
    user = users(:one)
    user.update_columns(locale_id: locales(:zulu).id)
    user.reload
    assert_not user.valid?
    assert_includes user.errors, :locale
  end

  test 'deleting scripts where they are the sole author' do
    user = users(:one)
    assert_equal user, scripts(:one).users.first
    user.destroy!
    assert_nil Script.find_by(id: scripts(:one).id)
  end

  test 'not deleting scripts where they are not the sole author' do
    user = users(:one)
    assert_equal user, scripts(:two).users.first
    user.destroy!
    assert_not_nil Script.find_by(id: scripts(:two).id)
  end

  [:geoff, :junior].each do |participant|
    test "deleting #{participant} deletes their conversations and related records" do
      conversation = conversations(:geoff_and_junior)
      message = messages(:geoff_and_junior_1)
      other_user = users((participant == :geoff) ? :junior : :geoff)
      conversation_notification = Notification.create!(user: other_user, item: conversation, notification_type: :new_conversation)
      message_notification = Notification.create!(user: other_user, item: message, notification_type: :new_message)
      report = Report.create!(item: message, reason: Report::REASON_SPAM, reporter: other_user)
      unrelated = Conversation.create!(starting_user: users(:one), users: [users(:one), users(:mod)])

      users(participant).destroy!

      assert_not Conversation.exists?(conversation.id)
      assert_not Message.exists?(message.id)
      assert_not Notification.exists?(conversation_notification.id)
      assert_not Notification.exists?(message_notification.id)
      assert_not Report.exists?(report.id)
      assert Conversation.exists?(unrelated.id)
    end
  end

  test 'pending message notifications are discarded after account deletion' do
    message = messages(:geoff_and_junior_1)
    MessageNotificationJob.perform_later(message)

    users(:geoff).destroy!

    assert_nothing_raised { perform_enqueued_jobs(only: MessageNotificationJob) }
  end

  test 'deleting a banned user' do
    user = users(:one)
    user.update!(banned_at: Time.current)
    assert_difference -> { BannedEmailHash.count } => 1 do
      assert_changes -> { User.email_previously_banned_and_deleted?(user.email) }, from: false, to: true do
        user.destroy!
      end
    end
  end

  test 'banning related users propagates comment deletion' do
    user = users(:one)
    related_user = users(:geoff)
    related_user.update_columns(canonical_email: user.canonical_email)
    related_comment = comments(:script_comment)
    SpammyEmailDomainBannerJob.stubs(:perform_async)

    user.ban!(moderator: users(:mod), delete_comments: true, delete_scripts: false)

    assert related_user.reload.banned?
    assert related_comment.reload.soft_deleted?
  end

  test 'banning related users does not derive comment deletion from script deletion' do
    user = users(:one)
    related_user = users(:geoff)
    related_user.update_columns(canonical_email: user.canonical_email)
    related_comment = comments(:script_comment)
    SpammyEmailDomainBannerJob.stubs(:perform_async)

    user.ban!(moderator: users(:mod), delete_comments: false, delete_scripts: true)

    assert related_user.reload.banned?
    assert_not related_comment.reload.soft_deleted?
  end

  test 'blocked_from_reporting_until with no reports' do
    user = users(:one)
    assert_nil user.blocked_from_reporting_until
  end

  test 'blocked_from_reporting_until with reports' do
    user = users(:one)
    4.times { Report.create!(reporter: user, result: Report::RESULT_DISMISSED, item: Script.first, reason: Report::REASON_SPAM) }
    assert_nil user.blocked_from_reporting_until
    Report.create!(reporter: user, result: Report::RESULT_DISMISSED, item: Script.first, reason: Report::REASON_SPAM)
    assert_not_nil user.blocked_from_reporting_until
    Report.last.update!(result: Report::RESULT_UPHELD)
    assert_nil user.blocked_from_reporting_until
  end

  test 'invisible characters are OK if they do not match an existing user' do
    new_user = User.new(name: "i like weird\u2064chars", email: 'test@aol.com', password: 'password')
    assert new_user.valid?, new_user.errors.messages
  end

  test 'invisible characters are not OK if they match an existing user' do
    existing_user = users(:one)
    new_user = User.new(name: 'foo', email: 'test@aol.com', password: 'password')
    assert new_user.valid?, new_user.errors.messages
    new_user.name = existing_user.name
    new_user.name.insert(2, "\u2064")
    assert_not new_user.valid?
  end

  test 'reserved unicode characters are not OK' do
    new_user = User.new(name: "i like weird\ufff7chars", email: 'test@myexample.com', password: 'password')
    assert_not new_user.valid?, new_user.errors.messages
  end

  test '#search_data' do
    assert_not_empty User.first.search_data
  end

  test 'serialization does not expose fields outside the public allowlist' do
    user = users(:one)

    serialized = user.serializable_hash(only: [:id, :email, :encrypted_password, :current_sign_in_ip, :otp_secret])

    assert_includes serialized.keys, 'id'
    assert_includes serialized.keys, :url
    assert_not_includes serialized.keys, 'email'
    assert_not_includes serialized.keys, 'encrypted_password'
    assert_not_includes serialized.keys, 'current_sign_in_ip'
    assert_not_includes serialized.keys, 'otp_secret'
  end

  test 'serialization does not expose public fields through excluded options' do
    user = users(:one)

    serialized = user.serializable_hash(only: [:name])

    assert_includes serialized.keys, 'name'
    assert_not_includes serialized.keys, 'email'
  end

  test 'invalidating all sessions persists a new token, even on an invalid record' do
    user = users(:one)
    user.update_columns(locale_id: locales(:zulu).id)
    old_salt = user.authenticatable_salt

    user.invalidate_all_sessions!

    assert_not_equal old_salt, user.authenticatable_salt
    assert_equal user.authenticatable_salt, User.find(user.id).authenticatable_salt
    assert_not user.changed?
  end

  test 'invalidating all sessions does nothing for new or destroyed users' do
    new_user = User.new
    new_user.invalidate_all_sessions!
    assert_nil new_user.session_token

    user = users(:consumer)
    user.destroy!
    user.invalidate_all_sessions!
    assert_nil user.session_token
  end
end
