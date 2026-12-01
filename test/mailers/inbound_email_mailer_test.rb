require 'test_helper'
require 'action_mailbox/test_helper'

class InboundEmailMailerTest < ActiveSupport::TestCase
  include ActionMailbox::TestHelper

  setup do
    ApplicationSettings.stubs(:fetch).with('inbound_email_forward_to').returns('owner@example.com')
    ActionMailer::Base.deliveries.clear
  end

  test 'routes mail to the forwarder and preserves the original message' do
    original = Mail.new do
      from 'Sender <sender@example.com>'
      to 'anything@greasyfork.org'
      reply_to 'Replies <replies@example.com>'
      subject 'A question'
      body 'The message'
      add_file filename: 'example.txt', content: 'attachment contents'
    end
    source = original.encoded

    inbound = receive_inbound_email_from_source(source)
    forwarded = ActionMailer::Base.deliveries.last

    assert inbound.delivered?
    assert_equal ['owner@example.com'], forwarded.to
    assert_equal ['replies@example.com'], forwarded.reply_to
    assert_equal ['noreply@greasyfork.org'], forwarded.from
    assert_equal 'postmaster@mail.greasyfork.org', forwarded.smtp_envelope_from
    assert_equal 'Fwd: A question', forwarded.subject
    assert_equal source, forwarded.attachments['message.eml'].decoded
  end

  test 'replies to the sender when there is no reply-to' do
    receive_inbound_email_from_mail(from: 'sender@example.com', to: 'other@greasyfork.org', subject: 'Hello', body: 'Hello')

    assert_equal ['sender@example.com'], ActionMailer::Base.deliveries.last.reply_to
  end

  test 'delivery errors fail processing' do
    inbound = create_inbound_email_from_mail(from: 'sender@example.com', to: 'other@greasyfork.org', body: 'Hello')
    Mail::TestMailer.any_instance.expects(:deliver!).raises(Net::SMTPServerBusy.new('temporary failure'))

    assert_raises(Net::SMTPServerBusy) { inbound.route }
    assert inbound.reload.failed?
  end

  test 'does not forward delivery failure notices' do
    source = <<~EML
      Return-Path: <MAILER-DAEMON>
      From: Mail Delivery System <MAILER-DAEMON@greasyfork.org>
      To: noreply@greasyfork.org
      Subject: Undelivered Mail Returned to Sender
      Content-Type: multipart/report; report-type=delivery-status; boundary="b"

      --b
      Content-Type: text/plain

      Could not be delivered.
      --b
      Content-Type: message/delivery-status

      Final-Recipient: rfc822; someone@example.com
      Action: failed
      Status: 5.1.1
      --b--
    EML

    inbound = receive_inbound_email_from_source(source)

    assert inbound.delivered?
    assert_empty ActionMailer::Base.deliveries
  end

  test 'does not forward null-sender mail' do
    inbound = receive_inbound_email_from_source("Return-Path: <>\nFrom: a@example.com\nTo: noreply@greasyfork.org\nSubject: Auto\n\nHi\n")

    assert inbound.delivered?
    assert_empty ActionMailer::Base.deliveries
  end
end
