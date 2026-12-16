require 'test_helper'
require 'action_mailbox/test_helper'

class ConfirmationMailboxTest < ActiveSupport::TestCase
  include ActionMailbox::TestHelper

  setup do
    ApplicationSettings.stubs(:[]).with('inbound_confirmation_enabled').returns(true)
    @user = users(:consumer)
    @user.update_columns(confirmation_token: 'devise-confirmation-token', confirmation_sent_at: Time.current)
    @token = InboundEmailConfirmationToken.generate(@user)
  end

  test 'confirms a matching sender with a valid token addressed by envelope' do
    inbound = receive_confirmation(delivered_to: 'confirm@greasyfork.org', to: 'other@greasyfork.org')

    assert inbound.delivered?
    assert @user.reload.confirmed?
  end

  test 'confirms a pending email change rather than the old address' do
    @user = users(:one)
    @user.update_columns(unconfirmed_email: 'new@example.com', confirmation_token: 'changed-token', confirmation_sent_at: Time.current)
    @token = InboundEmailConfirmationToken.generate(@user)

    receive_confirmation(from: 'new@example.com')

    assert_equal 'new@example.com', @user.reload.email
    assert_nil @user.unconfirmed_email
  end

  test 'rejects mismatched and ambiguous senders' do
    [
      { from: 'attacker@example.com' },
      { duplicate_from: true },
    ].each do |options|
      receive_confirmation(**options)
      assert_not @user.reload.confirmed?, options.inspect
    end
  end

  test 'rejects invalid, expired, and stale tokens' do
    receive_confirmation(subject: 'invalid')
    assert_not @user.reload.confirmed?

    travel 24.hours do
      receive_confirmation
      assert_not @user.reload.confirmed?
    end

    @user.update_columns(confirmation_token: 'replacement-token')
    receive_confirmation
    assert_not @user.reload.confirmed?
  end

  test 'rejects a tampered compact token' do
    parts = @token.split('.')
    parts[0] = users(:geoff).id.to_s(36)
    receive_confirmation(subject: parts.join('.'), from: users(:geoff).email)
    assert_not users(:geoff).reload.confirmed?

    parts = @token.split('.')
    parts[1] = (parts[1].to_i(36) + 60).to_s(36)
    receive_confirmation(subject: parts.join('.'))
    assert_not @user.reload.confirmed?

    parts = @token.split('.')
    parts[2][0] = (parts[2][0] == 'A') ? 'B' : 'A'
    receive_confirmation(subject: parts.join('.'))
    assert_not @user.reload.confirmed?
  end

  test 'accepts existing Rails confirmation tokens until expiry' do
    @token = @user.generate_token_for(:inbound_email_confirmation)
    travel 25.hours do
      receive_confirmation
      assert_not @user.reload.confirmed?
    end

    receive_confirmation
    assert @user.reload.confirmed?
  end

  test 'compact tokens fit a recommended subject line length' do
    user = User.new(id: InboundEmailConfirmationToken::MAX_USER_ID, email: 'test@example.com', confirmation_token: 'existing')
    travel_to Time.utc(2200, 1, 1) do
      token = InboundEmailConfirmationToken.generate(user)
      message = Mail.new(subject: token)

      assert_operator "Subject: #{token}".bytesize, :<=, 78
      assert_equal token, Mail.read_from_string(message.encoded).subject
    end
  end

  test 'does not accept the normal confirmation token as an alternate token' do
    assert User.confirm_by_token(@token).errors.any?
    assert_not @user.reload.confirmed?
    receive_confirmation(subject: @user.confirmation_token)
    assert_not @user.reload.confirmed?
    assert_not_includes @token, @user.confirmation_token
  end

  test 'the normal confirmation link continues to work' do
    User.confirm_by_token(@user.confirmation_token)
    assert @user.reload.confirmed?
  end

  test 'does not confirm when the envelope recipient is missing' do
    Rails.logger.expects(:warn).with('Inbound email confirmation rejected: invalid recipient or sender')
    receive_confirmation(delivered_to: nil)
    assert_not @user.reload.confirmed?
  end

  test 'the old address cannot confirm a pending email change' do
    @user = users(:one)
    @user.update_columns(unconfirmed_email: 'new@example.com', confirmation_token: 'changed-token', confirmation_sent_at: Time.current)
    @token = InboundEmailConfirmationToken.generate(@user)

    receive_confirmation

    assert_equal 'new@example.com', @user.reload.unconfirmed_email
    assert_equal 'timmy@example.com', @user.email
  end

  test 'does not use a confirmation token for a changed email address' do
    @user.update_columns(email: 'new@example.com')
    receive_confirmation
    assert_not @user.reload.confirmed?
  end

  test 'envelope recipient takes precedence over forged destination headers' do
    ApplicationSettings.stubs(:fetch).with('inbound_email_forward_to').returns('owner@example.com')
    ActionMailer::Base.deliveries.clear

    receive_confirmation(delivered_to: 'other@greasyfork.org')

    assert_not @user.reload.confirmed?
    assert_equal ['owner@example.com'], ActionMailer::Base.deliveries.last.to
  end

  test 'the first delivered-to header takes precedence over a forged one' do
    ApplicationSettings.stubs(:fetch).with('inbound_email_forward_to').returns('owner@example.com')
    ActionMailer::Base.deliveries.clear

    receive_confirmation(delivered_to: 'confirm@greasyfork.org', envelope_recipient: 'other@greasyfork.org')

    assert_not @user.reload.confirmed?
    assert_equal ['owner@example.com'], ActionMailer::Base.deliveries.last.to
  end

  test 'a forged delivered-to header does not block the actual confirmation recipient' do
    receive_confirmation(delivered_to: 'other@greasyfork.org', envelope_recipient: 'confirm@greasyfork.org')

    assert @user.reload.confirmed?
  end

  private

  def receive_confirmation(from: @user.email, to: 'confirm@greasyfork.org', subject: @token,
                           delivered_to: 'confirm@greasyfork.org', envelope_recipient: nil, duplicate_from: false)
    message = Mail.new do
      from from
      to to
      subject subject
      body 'Confirmation request'
    end
    message.header['Delivered-To'] = delivered_to if delivered_to
    source = message.encoded
    source = "Delivered-To: #{envelope_recipient}\n#{source}" if envelope_recipient
    source = "From: attacker@example.com\n#{source}" if duplicate_from
    receive_inbound_email_from_source(source)
  end
end
