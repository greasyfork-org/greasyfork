require 'test_helper'

class MessageTest < ActiveSupport::TestCase
  def new_message
    Message.new(conversation: conversations(:geoff_and_junior), poster: users(:geoff), content: 'Test', content_markup: 'markdown')
  end

  test 'messages accept mixed image and text attachments' do
    message = new_message
    files = [
      { io: Rails.public_path.join('images/blacklogo16.png').open, filename: 'image.png', content_type: 'image/png' },
      { io: StringIO.new('plain text'), filename: 'notes.txt', content_type: 'text/plain' },
      { io: StringIO.new('log entry'), filename: 'debug.log', content_type: 'text/plain' },
      { io: StringIO.new('{"enabled":true}'), filename: 'settings.json', content_type: 'application/json' },
    ]
    message.attachments.attach(files)

    assert message.valid?, message.errors.full_messages
  end

  test 'messages reject invalid text attachments' do
    message = new_message
    message.attachments.attach(io: StringIO.new('{invalid json'), filename: 'settings.json', content_type: 'application/json')

    assert_not message.valid?
    assert_includes message.errors[:attachments], I18n.t('attachments.invalid_text_attachment')
  end

  test 'message images and text files share the attachment count and size limits' do
    message = new_message
    files = 3.times.flat_map do |index|
      [
        { io: Rails.public_path.join('images/blacklogo16.png').open, filename: "image-#{index}.png", content_type: 'image/png' },
        { io: StringIO.new('plain text'), filename: "notes-#{index}.txt", content_type: 'text/plain' },
      ]
    end
    message.attachments.attach(files)

    assert_not message.valid?
    assert message.errors.of_kind?(:attachments, :limit_max_exceeded)

    message = new_message
    message.attachments.attach(io: StringIO.new('a' * Rails.configuration.screenshot_max_size), filename: 'large.txt', content_type: 'text/plain')

    assert_not message.valid?
    assert message.errors.of_kind?(:attachments, :file_size_not_less_than)
  end
end
