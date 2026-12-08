require 'test_helper'
require 'action_mailbox/test_helper'

class InboundEmailAttachmentTouchTest < ActiveSupport::TestCase
  include ActionMailbox::TestHelper

  self.use_transactional_tests = false

  test 'attachment changes do not touch inbound emails' do
    inbound = create_inbound_email_from_mail(status: :pending, from: 'sender@example.com', to: 'test@greasyfork.org', body: 'Hello')
    original_updated_at = inbound.reload.updated_at
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('attachment'), filename: 'test.txt')

    travel 1.minute do
      attachment = ActiveStorage::Attachment.create!(record: inbound, name: 'extra', blob: blob)
      assert_equal original_updated_at, inbound.reload.updated_at

      attachment.touch
      blob.update!(metadata: blob.metadata.merge('test_key' => 'value'))
      attachment.update!(name: 'renamed')
      assert_equal original_updated_at, inbound.reload.updated_at

      attachment.destroy!
      assert_equal original_updated_at, inbound.reload.updated_at

      attachment = ActiveStorage::Attachment.create!(record: inbound, name: 'extra', blob: blob)
      attachment.purge_later
      assert_equal original_updated_at, inbound.reload.updated_at

      attachment = ActiveStorage::Attachment.create!(record: inbound, name: 'extra', blob: blob)
      attachment.purge
      assert_equal original_updated_at, inbound.reload.updated_at

      inbound.touch
      assert_operator inbound.reload.updated_at, :>, original_updated_at

      inbound.update_columns(updated_at: original_updated_at)
      inbound.processing!
      assert inbound.reload.processing?
      assert_operator inbound.updated_at, :>, original_updated_at
    end
  end

  test 'attachment changes still touch other owners' do
    user = User.first
    original_updated_at = user.updated_at
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('attachment'), filename: 'test.txt')

    travel 1.minute do
      attachment = ActiveStorage::Attachment.create!(record: user, name: 'extra', blob: blob)
      assert_operator user.reload.updated_at, :>, original_updated_at

      user.update_columns(updated_at: original_updated_at)
      blob.update!(metadata: blob.metadata.merge('test_key' => 'value'))
      assert_operator user.reload.updated_at, :>, original_updated_at

      user.update_columns(updated_at: original_updated_at)
      attachment.purge_later
      assert_operator user.reload.updated_at, :>, original_updated_at
    end
  end

  test 'multiple configured models are not touched by attachment changes' do
    inbound = create_inbound_email_from_mail(from: 'sender@example.com', to: 'test@greasyfork.org', body: 'Hello')
    user = User.first
    original_inbound_updated_at = inbound.reload.updated_at
    original_user_updated_at = user.updated_at
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new('attachment'), filename: 'test.txt')

    stub_const(AttachmentTouchSuppression, :MODELS, %w[ActionMailbox::InboundEmail User]) do
      travel 1.minute do
        ActiveStorage::Attachment.create!(record: inbound, name: 'extra', blob: blob)
        ActiveStorage::Attachment.create!(record: user, name: 'extra', blob: blob)

        assert_equal original_inbound_updated_at, inbound.reload.updated_at
        assert_equal original_user_updated_at, user.reload.updated_at
      end
    end
  end
end
