require 'test_helper'
require 'action_mailbox/test_helper'

class InboundEmailReceiverTest < ActiveSupport::TestCase
  include ActionMailbox::TestHelper
  include ActiveJob::TestHelper

  test 'defers duplicates until the existing message has been delivered' do
    inbound = create_inbound_email_from_mail(from: 'sender@example.com', to: 'test@greasyfork.org', body: 'Hello')
    source = inbound.source
    inbound.pending!

    assert_raises(RuntimeError) { InboundEmailReceiver.receive(source) }
    assert_equal 1, ActionMailbox::InboundEmail.where(message_checksum: inbound.message_checksum).count

    inbound.delivered!
    assert_nothing_raised { InboundEmailReceiver.receive(source) }
    assert_equal 1, ActionMailbox::InboundEmail.where(message_checksum: inbound.message_checksum).count
  end

  test 'records a new message for routing' do
    source = Mail.new(from: 'sender@example.com', to: 'test@greasyfork.org', body: 'Hello').encoded

    assert_enqueued_with(job: ActionMailbox::RoutingJob, queue: 'default') do
      assert_difference('ActionMailbox::InboundEmail.count', 1) { InboundEmailReceiver.receive(source) }
    end
    assert ActionMailbox::InboundEmail.last.pending?
  end

  test 'propagates database errors without retrying' do
    error = Mysql2::Error.new('database error', nil, 1020)
    ActionMailbox::InboundEmail.expects(:find_by).once.raises(error)

    assert_same error, assert_raises(Mysql2::Error) { InboundEmailReceiver.receive('source') }
  end
end
