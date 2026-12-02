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

  test 'retries error 1020 from the beginning of receipt' do
    order = sequence('receipt')
    ActionMailbox::InboundEmail.expects(:find_by).in_sequence(order).raises(mysql_statement_error(1020))
    ActionMailbox::InboundEmail.expects(:find_by).in_sequence(order).returns(nil)
    ActionMailbox::InboundEmail.expects(:create_and_extract_message_id!).with('source').returns(true)
    ActionMailbox::InboundEmail.expects(:lease_connection).returns(stub(transaction_open?: false))
    InboundEmailReceiver.expects(:sleep).once

    assert_nothing_raised { InboundEmailReceiver.receive('source') }
  end

  test 'does not accept an undelivered email after an error during creation' do
    order = sequence('receipt')
    ActionMailbox::InboundEmail.expects(:find_by).in_sequence(order).returns(nil)
    ActionMailbox::InboundEmail.expects(:create_and_extract_message_id!).raises(mysql_statement_error(1020))
    ActionMailbox::InboundEmail.expects(:find_by).in_sequence(order).returns(stub(id: 129, status: 'pending', delivered?: false))
    ActionMailbox::InboundEmail.expects(:lease_connection).returns(stub(transaction_open?: false))
    InboundEmailReceiver.expects(:sleep).once

    assert_match(/delivery must be resolved/, assert_raises(RuntimeError) { InboundEmailReceiver.receive('source') }.message)
  end

  test 'accepts an email delivered after an error during creation' do
    order = sequence('receipt')
    ActionMailbox::InboundEmail.expects(:find_by).in_sequence(order).returns(nil)
    ActionMailbox::InboundEmail.expects(:create_and_extract_message_id!).raises(mysql_statement_error(1020))
    ActionMailbox::InboundEmail.expects(:find_by).in_sequence(order).returns(stub(delivered?: true))
    ActionMailbox::InboundEmail.expects(:lease_connection).returns(stub(transaction_open?: false))
    InboundEmailReceiver.expects(:sleep).once

    assert_nothing_raised { InboundEmailReceiver.receive('source') }
  end

  test 'gives up after three attempts on error 1020' do
    ActionMailbox::InboundEmail.expects(:find_by).times(3).raises(mysql_statement_error(1020))
    ActionMailbox::InboundEmail.expects(:lease_connection).times(3).returns(stub(transaction_open?: false))
    InboundEmailReceiver.expects(:sleep).twice

    assert_raises(ActiveRecord::StatementInvalid) { InboundEmailReceiver.receive('source') }
  end

  test 'does not retry unrelated database errors' do
    ActionMailbox::InboundEmail.expects(:find_by).once.raises(mysql_statement_error(1205))
    InboundEmailReceiver.expects(:sleep).never

    assert_raises(ActiveRecord::StatementInvalid) { InboundEmailReceiver.receive('source') }
  end

  test 'does not retry inside an outer transaction' do
    ActionMailbox::InboundEmail.expects(:find_by).once.raises(mysql_statement_error(1020))
    ActionMailbox::InboundEmail.expects(:lease_connection).returns(stub(transaction_open?: true))
    InboundEmailReceiver.expects(:sleep).never

    assert_raises(ActiveRecord::StatementInvalid) { InboundEmailReceiver.receive('source') }
  end

  private

  def mysql_statement_error(number)
    raise ActiveRecord::StatementInvalid, 'database error', cause: Mysql2::Error.new('database error', nil, number)
  rescue ActiveRecord::StatementInvalid => e
    e
  end
end
