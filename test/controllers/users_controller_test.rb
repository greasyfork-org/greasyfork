require 'test_helper'

class UsersControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'the owned defunct-site notification is marked read on the filtered profile' do
    user = users(:one)
    other_user = users(:geoff)
    site = DefunctSite.create!(domain: 'example.com')
    notification = Notification.create!(user:, item: site, notification_type: :defunct_site)
    foreign_notification = Notification.create!(user: other_user, item: site, notification_type: :defunct_site)
    unrelated = Notification.create!(user:, item: scripts(:one), notification_type: :consecutive_bad_ratings)
    sign_in user

    get user_path(user, locale: :en, site: site.domain)
    assert notification.reload.read?

    notification.update!(read_at: nil)
    get user_path(user, locale: :en, site: 'other.com')
    assert_not notification.reload.read?
    get user_path(other_user, locale: :en, site: site.domain)
    assert_not foreign_notification.reload.read?
    get user_path(user, locale: :en, site: site.domain)
    assert notification.reload.read?

    notification.update!(read_at: nil)
    get user_path("#{user.id}-old-name", locale: :en, site: site.domain)
    assert_redirected_to notification.path(locale: :en)
    follow_redirect!
    assert_response :success
    assert notification.reload.read?
    assert_not foreign_notification.reload.read?
    assert_not unrelated.reload.read?
    assert_select '.notification-widget', text: '1'
    read_at = notification.read_at
    get notification.path(locale: :en)
    assert_equal read_at, notification.reload.read_at

    sign_out user
    get foreign_notification.path(locale: :en)
    assert_not foreign_notification.reload.read?
  end

  test 'preferred locale chooser only offers supported locales' do
    sign_in users(:one)
    get edit_user_registration_path(locale: :en)

    assert_response :success
    assert_select "select[name='user[locale_id]'] option[value='#{locales(:portuguese).id}']", count: 1
    assert_select "select[name='user[locale_id]'] option[value='#{locales(:zulu).id}']", count: 0
  end

  test 'updating the preferred locale redirects to the selected locale' do
    user = users(:one)
    sign_in user

    get edit_user_registration_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    patch user_registration_path(locale: :en), params: { authenticity_token: token, user: { locale_id: locales(:french).id } }
    assert_redirected_to user_path(user, locale: :fr)
    assert_equal locales(:french).id, user.reload.locale_id
  end

  test 'sending the usual confirmation email offers the alternate instructions' do
    ApplicationSettings.stubs(:[]).with('inbound_confirmation_enabled').returns(true)
    user = users(:consumer)
    sign_in user

    get user_path(user, locale: :en)
    csrf_token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post '/en/users/send_confirmation_email', params: { authenticity_token: csrf_token }
    assert_response :redirect
    follow_redirect!
    assert_select "a[href='#{user_email_confirmation_path(locale: :en)}']", text: /Didn't receive/
  end

  test 'offers alternate instructions when an email change awaits confirmation' do
    ApplicationSettings.stubs(:[]).with('inbound_confirmation_enabled').returns(true)
    user = users(:one)
    user.update_columns(unconfirmed_email: 'new@example.com', confirmation_token: 'changed-token', confirmation_sent_at: Time.current)
    sign_in user

    get edit_user_registration_path(locale: :en)
    assert_select "a[href='#{user_email_confirmation_path(locale: :en)}']", text: /Didn't receive/
    get user_email_confirmation_path(locale: :en)
    assert_includes response.body, 'new@example.com'
  end

  test 'shows alternate confirmation instructions only to the signed-in user' do
    ApplicationSettings.stubs(:[]).with('inbound_confirmation_enabled').returns(true)
    user = users(:consumer)
    user.update_columns(confirmation_token: 'devise-confirmation-token', confirmation_sent_at: Time.current)
    sign_in user

    get user_email_confirmation_path(locale: :en)
    assert_response :ok
    assert_includes response.body, user.email
    link = response.parsed_body.at_css('a[href^="mailto:confirm@greasyfork.org?"]')
    assert link
    assert_equal 'confirm@greasyfork.org', link.text
    token = response.parsed_body.at_css('code').text
    assert_equal token, Rack::Utils.parse_query(link['href'].split('?', 2).last)['subject']
    assert_equal user, InboundEmailConfirmationToken.find(token)
    assert_includes response.body, 'Leave the body blank'
    assert_not_includes response.body, user.confirmation_token
    assert_includes response.headers['Cache-Control'], 'no-store'

    get user_path(user, locale: :en)
    assert_select "a[href='#{user_email_confirmation_path(locale: :en)}']", text: /Didn't receive/

    sign_out user
    get user_email_confirmation_path(locale: :en)
    assert_response :redirect
  end

  test 'does not offer alternate confirmation when disabled or not pending' do
    user = users(:one)
    sign_in user
    ApplicationSettings.stubs(:[]).with('inbound_confirmation_enabled').returns(false)
    get user_email_confirmation_path(locale: :en)
    assert_response :not_found

    ApplicationSettings.stubs(:[]).with('inbound_confirmation_enabled').returns(true)
    get user_email_confirmation_path(locale: :en)
    assert_response :not_found
  end

  test 'render user as json' do
    get user_url(users(:consumer), locale: :en, format: :json, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render users as json' do
    stub_es(User)
    get users_url(locale: :en, format: :json, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render users as jsonp' do
    stub_es(User)
    get users_url(locale: :en, format: :jsonp, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'banning users with the same IP soft-deletes their scripts' do
    moderator = users(:mod)
    user = users(:one)
    other_user = users(:geoff)
    ip = '198.51.100.10'
    user.update_columns(current_sign_in_ip: ip)
    other_user.update_columns(current_sign_in_ip: ip)
    script = scripts(:one)
    other_script = scripts(:two)
    other_script.authors.where(user: user).delete_all
    User.expects(:search).with('*', where: { ip:, banned: false }).returns(User.where(id: [user.id, other_user.id]))
    sign_in moderator

    get user_path(moderator, locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post ban_with_ip_users_path(locale: :en, same_ip: user.id), params: { authenticity_token: token }

    assert_response :redirect
    assert script.reload.deleted?
    assert other_script.reload.deleted?
    assert_not_nil script.deleted_at
    assert_not_nil other_script.deleted_at
  end

  test 'banning an email domain bans matching users and deletes their scripts and comments' do
    moderator = users(:mod)
    user = users(:one)
    other_user = users(:geoff)
    already_banned = users(:banned)
    domain = 'spam.example'
    [user, other_user, already_banned].each { |u| u.update_columns(email_domain: domain) }
    users(:consumer).update_columns(email_domain: "other.#{domain}")
    script = scripts(:one)
    other_script = scripts(:two)
    other_script.authors.where(user:).delete_all
    comment = comments(:non_script_comment)
    original_banned_at = already_banned.banned_at
    sign_in moderator

    get user_path(moderator, locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post ban_with_email_domain_users_path(locale: :en, email_domain: domain), params: { authenticity_token: token }

    assert_redirected_to users_path(locale: :en, email_domain: domain)
    assert user.reload.banned?
    assert other_user.reload.banned?
    assert_not users(:consumer).reload.banned?
    assert_equal original_banned_at, already_banned.reload.banned_at
    assert script.reload.deleted?
    assert other_script.reload.deleted?
    assert_not_nil comment.reload.deleted_at
    assert comment.spam_deleted?
    [user, other_user].each do |banned_user|
      action = ModeratorAction.find_by!(user: banned_user, action_taken: :ban)
      assert_equal moderator, action.moderator
      assert_equal I18n.t('reports.reason.spam', locale: :en), action.reason
    end
  end

  test 'email domain bulk ban requires a moderator and a nonblank domain' do
    user = users(:one)
    user.update_columns(email_domain: 'spam.example')
    sign_in user
    get user_path(user, locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post ban_with_email_domain_users_path(locale: :en, email_domain: 'spam.example'), params: { authenticity_token: token }
    assert_response :forbidden
    assert_not user.reload.banned?

    sign_out user
    moderator = users(:mod)
    sign_in moderator
    get user_path(moderator, locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    assert_raises(ActionController::ParameterMissing) do
      post ban_with_email_domain_users_path(locale: :en), params: { authenticity_token: token, email_domain: '' }
    end
    assert_not user.reload.banned?
  end

  test 'only moderators see the email domain bulk ban link on a domain-filtered user list' do
    stub_es(User)
    moderator = users(:mod)
    sign_in moderator
    get users_path(locale: :en, email_domain: 'spam.example')
    assert_select "a[href='#{ban_with_email_domain_users_path(locale: :en, email_domain: 'spam.example')}'][data-turbo-method='POST'][data-turbo-confirm]"

    get users_path(locale: :en)
    assert_select 'a[data-turbo-method="POST"]', text: /email domain/, count: 0

    sign_out moderator
    get users_path(locale: :en, email_domain: 'spam.example')
    assert_select 'a[data-turbo-method="POST"]', text: /email domain/, count: 0
  end

  test 'email domain bulk ban allows 100 users but rejects 101 including already banned users' do
    domain = 'limit.example'
    user = users(:one)
    user.update_columns(email_domain: domain)
    User.insert_all!((1..100).map do |i|
      email = "limit#{i}@#{domain}"
      { name: "Limit user #{i}", email:, canonical_email: email, email_domain: domain, banned_at: Time.current }
    end)
    stub_es(User)
    sign_in users(:mod)

    get users_path(locale: :en, email_domain: domain)
    assert_select 'a[data-turbo-method="POST"]', text: /email domain/, count: 0
    assert_includes response.body, 'Cannot ban an email domain with more than 100 users.'
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post ban_with_email_domain_users_path(locale: :en, email_domain: domain), params: { authenticity_token: token }
    assert_redirected_to users_path(locale: :en, email_domain: domain)
    assert_equal 'Cannot ban an email domain with more than 100 users.', flash[:alert]
    assert_not user.reload.banned?

    User.find_by!(email: "limit100@#{domain}").delete
    get users_path(locale: :en, email_domain: domain)
    assert_select "a[href='#{ban_with_email_domain_users_path(locale: :en, email_domain: domain)}'][data-turbo-method='POST']"
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post ban_with_email_domain_users_path(locale: :en, email_domain: domain), params: { authenticity_token: token }
    assert_redirected_to users_path(locale: :en, email_domain: domain)
    assert user.reload.banned?
  end

  test 'does not show forum options or confirmation summary to users without comments' do
    user = users(:junior)
    assert_not user.comments.exists?
    user.update_columns(delete_confirmation_key: 'confirmation-key', delete_confirmation_expiry: 1.day.from_now)
    sign_in user

    get user_delete_info_path(locale: :en)
    assert_response :ok
    assert_select '#forum-content-options', count: 0

    get user_delete_confirm_path(locale: :en, key: 'confirmation-key')
    assert_response :ok
    assert_not_includes response.body, I18n.t('users.delete.confirmation.forum_content_retain')
  end

  test 'shows forum options when the user has only soft-deleted comments' do
    user = users(:consumer)
    user.comments.update_all(deleted_at: Time.current)
    assert user.comments.exists?
    assert_not user.comments.not_deleted.exists?
    sign_in user

    get user_delete_info_path(locale: :en)
    assert_response :ok
    assert_select '#forum-content-options', count: 1
  end

  [false, true].each do |delete_forum_content|
    test "account deletion #{delete_forum_content ? 'deletes' : 'retains'} forum content" do
      user = users(:one)
      discussion = discussions(:non_script_discussion)
      first_comment = comments(:non_script_comment)
      other_users_reply = comments(:non_script_comment_2)
      soft_deleted_discussion = discussion.dup
      soft_deleted_discussion.save!
      soft_deleted_discussion.update_columns(deleted_at: Time.current)
      other_discussion = discussion.dup
      other_discussion.poster = users(:geoff)
      other_discussion.save!
      other_discussion.comments.create!(poster: users(:geoff), text: 'Original post', text_markup: 'html', first_comment: true)
      reply = other_discussion.comments.create!(poster: user, text: 'My reply', text_markup: 'html')
      reply.update_columns(deleted_at: Time.current)
      sign_in user

      get user_delete_info_path(locale: :en)
      assert_response :ok
      assert_select 'input[name=delete_forum_content][type=radio][value="0"][checked]'
      assert_select 'input[name=delete_forum_content][type=radio][value="1"]:not([checked])'
      assert_select 'form[action*="delete_start"] > p + input[type=submit]', 1
      token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

      start_params = { authenticity_token: token, delete_forum_content: delete_forum_content ? '1' : '0' }
      post user_delete_start_path(locale: :en), params: start_params
      assert_response :redirect
      user.reload
      assert_equal delete_forum_content, user.delete_confirmation_forum_content?

      get user_delete_confirm_path(locale: :en, key: user.delete_confirmation_key)
      assert_response :ok
      assert_select 'input[name=delete_forum_content]', count: 0
      assert_includes response.body, delete_forum_content ? 'will be permanently deleted' : 'chose to retain discussions you started'
      token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

      post user_delete_complete_path(locale: :en), params: {
        key: user.delete_confirmation_key,
        delete_forum_content: (delete_forum_content ? '0' : '1'),
        authenticity_token: token,
      }

      assert_response :redirect
      assert_not User.exists?(user.id)
      assert_equal !delete_forum_content, Discussion.exists?(discussion.id)
      assert_equal !delete_forum_content, Discussion.exists?(soft_deleted_discussion.id)
      assert_equal !delete_forum_content, Comment.exists?(first_comment.id)
      assert_equal !delete_forum_content, Comment.exists?(other_users_reply.id)
      assert_equal !delete_forum_content, Comment.exists?(reply.id)
      assert Discussion.exists?(other_discussion.id)
    end
  end

  test 'invalid confirmation does not delete forum content' do
    user = users(:one)
    discussion = discussions(:non_script_discussion)
    user.update_columns(delete_confirmation_key: 'confirmation-key', delete_confirmation_expiry: 1.day.from_now, delete_confirmation_forum_content: true)
    sign_in user
    get user_delete_confirm_path(locale: :en, key: 'confirmation-key')
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

    post user_delete_complete_path(locale: :en), params: {
      key: 'wrong-key', delete_forum_content: '1', authenticity_token: token
    }

    assert_response :redirect
    assert User.exists?(user.id)
    assert Discussion.exists?(discussion.id)
  end

  test 'a new deletion request replaces the previous choice and confirmation key' do
    user = users(:one)
    sign_in user
    get user_delete_info_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

    post user_delete_start_path(locale: :en), params: { delete_forum_content: '1', authenticity_token: token }
    previous_key = user.reload.delete_confirmation_key
    assert user.delete_confirmation_forum_content?

    post user_delete_start_path(locale: :en), params: { authenticity_token: token }
    user.reload
    assert_not user.delete_confirmation_forum_content?
    assert_not_equal previous_key, user.delete_confirmation_key

    get user_delete_confirm_path(locale: :en, key: previous_key)
    assert_select 'form[action*="delete_complete"]', count: 0
    assert_includes response.body, 'keys do not match'
  end

  test 'cancelling account deletion does not delete forum content' do
    user = users(:one)
    discussion = discussions(:non_script_discussion)
    user.update_columns(delete_confirmation_key: 'confirmation-key', delete_confirmation_expiry: 1.day.from_now, delete_confirmation_forum_content: true)
    sign_in user
    get user_delete_confirm_path(locale: :en, key: 'confirmation-key')
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

    post user_delete_complete_path(locale: :en), params: {
      key: 'confirmation-key', delete_forum_content: '1', cancel: 'Cancel', authenticity_token: token
    }

    assert_response :redirect
    assert User.exists?(user.id)
    assert Discussion.exists?(discussion.id)
    assert_not user.reload.delete_confirmation_forum_content?
  end

  test 'account deletion failure rolls back forum deletion' do
    user = users(:one)
    discussion = discussions(:non_script_discussion)
    user.update_columns(delete_confirmation_key: 'confirmation-key', delete_confirmation_expiry: 1.day.from_now, delete_confirmation_forum_content: true)
    sign_in user
    get user_delete_confirm_path(locale: :en, key: 'confirmation-key')
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    User.any_instance.expects(:destroy!).raises(ActiveRecord::RecordNotDestroyed)

    assert_raises(ActiveRecord::RecordNotDestroyed) do
      post user_delete_complete_path(locale: :en), params: {
        key: 'confirmation-key', delete_forum_content: '1', authenticity_token: token
      }
    end

    assert User.exists?(user.id)
    assert Discussion.exists?(discussion.id)
    assert Comment.exists?(comments(:non_script_comment).id)
  end
end
