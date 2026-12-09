require 'test_helper'

class CommentNotificationJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test 'discards a queued notification when the comment has been deleted' do
    comment = comments(:non_script_comment_2)
    CommentNotificationJob.perform_later(comment)
    comment.destroy!

    assert_performed_jobs 1, only: CommentNotificationJob do
      perform_enqueued_jobs(only: CommentNotificationJob)
    end
  end

  test 'sends notifications for an existing comment' do
    comment = comments(:non_script_comment_2)
    Comment.any_instance.expects(:send_notifications!).once
    CommentNotificationJob.perform_later(comment)

    perform_enqueued_jobs(only: CommentNotificationJob)
  end
end
