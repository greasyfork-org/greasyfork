require 'test_helper'

class CommentTest < ActiveSupport::TestCase
  test 'deleting the first comment deletes the whole discussion' do
    comment1 = comments(:non_script_comment)
    comment2 = comments(:non_script_comment_2)
    discussion = comment1.discussion
    comment1.destroy!
    assert Discussion.where(id: discussion.id).none?
    assert Comment.where(id: [comment1.id, comment2.id]).none?
  end

  test 'deleting the second comment does not delete the whole discussion' do
    comment1 = comments(:non_script_comment)
    comment2 = comments(:non_script_comment_2)
    discussion = comment1.discussion
    comment2.destroy!
    assert Discussion.where(id: discussion.id).any?
    assert Comment.where(id: comment1.id).any?
    assert Comment.where(id: comment2.id).none?
  end

  test 'soft-deleting the first comment soft-deletes the whole discussion' do
    comment1 = comments(:non_script_comment)
    comment2 = comments(:non_script_comment_2)
    discussion = comment1.discussion
    comment1.soft_destroy!
    assert discussion.reload.soft_deleted?
    assert comment1.reload.soft_deleted?
    assert comment2.reload.soft_deleted?
  end

  test 'soft-deleting the second comment does not soft-deletes the whole discussion' do
    comment1 = comments(:non_script_comment)
    comment2 = comments(:non_script_comment_2)
    discussion = comment1.discussion
    comment2.soft_destroy!
    assert_not discussion.reload.soft_deleted?
    assert_not comment1.reload.soft_deleted?
    assert comment2.reload.soft_deleted?
  end

  test 'comment is deletable by user who posted it immediately after posting' do
    comment = comments(:non_script_comment_2)
    assert comment.deletable_by?(comment.poster)
  end

  test 'comment is not deletable by user who posted it long after posting' do
    travel_to 1.hour.from_now do
      comment = comments(:non_script_comment_2)
      assert_not comment.deletable_by?(comment.poster)
    end
  end

  test 'comment is not deletable by another user' do
    comment = comments(:non_script_comment_2)
    assert_not comment.deletable_by?(users(:one))
  end

  test 'comment attachments accept images, plain text, and valid JSON files together' do
    comment = comments(:non_script_comment_2)
    comment.attachments.attach(io: Rails.public_path.join('images/blacklogo16.png').open, filename: 'screenshot.png', content_type: 'image/png')
    comment.attachments.attach(io: StringIO.new('log entry'), filename: 'debug.log', content_type: 'text/plain')
    comment.attachments.attach(io: StringIO.new('plain text'), filename: 'notes.txt', content_type: 'text/plain')
    comment.attachments.attach(io: StringIO.new('{"enabled":true}'), filename: 'settings.json', content_type: 'application/json')

    assert comment.valid?, comment.errors.full_messages
  end

  test 'comment text attachments reject disallowed extensions and malformed JSON' do
    comment = comments(:non_script_comment_2)
    comment.attachments.attach(io: StringIO.new('console.log("not a script attachment")'), filename: 'script.js', content_type: 'text/plain')

    assert_not comment.valid?
    assert comment.errors[:attachments].any?

    comment = comments(:non_script_comment_2)
    comment.attachments.attach(io: StringIO.new('{invalid json'), filename: 'settings.json', content_type: 'application/json')

    assert_not comment.valid?
    assert comment.errors[:attachments].any?
  end

  test 'comment image and text attachments share the attachment limit' do
    comment = comments(:non_script_comment_2)
    3.times do |index|
      comment.attachments.attach(io: Rails.public_path.join('images/blacklogo16.png').open, filename: "image-#{index}.png", content_type: 'image/png')
      comment.attachments.attach(io: StringIO.new('plain text'), filename: "notes-#{index}.txt", content_type: 'text/plain')
    end

    assert_not comment.valid?
    assert comment.errors[:attachments].any?
  end

  test 'soft deleting a comment deletes related notifications' do
    comment = comments(:non_script_comment_2)
    Notification.create!(user: User.first, notification_type: Notification::NOTIFICATION_TYPE_NEW_COMMENT, item: comment)
    assert_difference -> { Notification.count } => -1 do
      comment.soft_destroy!
    end
  end
end
