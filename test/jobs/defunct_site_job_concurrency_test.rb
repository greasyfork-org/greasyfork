require 'test_helper'
require 'timeout'

class DefunctSiteJobConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test 'rejection waits for an in-progress deletion using that site' do
    script = scripts(:example_com_application)
    original_script = script.attributes.slice('delete_type', 'delete_reason', 'deleted_at', 'updated_at')
    site = DefunctSite.suggest!('example.com', users(:one))
    site.review!('accepted', users(:admin))
    site.update!(reviewed_at: 8.days.ago)
    admin_id = users(:admin).id

    entered = Queue.new
    release = Queue.new
    rejection_started = Queue.new
    rejection_finished = Queue.new
    subscriber = lambda do |_name, _start, _finish, _id, payload|
      if Thread.current[:defunct_site_cleanup_test] && payload[:sql].match?(/\bFROM `defunct_sites`.* FOR UPDATE/i)
        entered << true
        release.pop
      end
    end

    cleanup_thread = Thread.new do
      Thread.current[:defunct_site_cleanup_test] = true
      ActiveRecord::Base.connection_pool.with_connection do
        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { DefunctSiteJob.new.perform }
      end
    end
    Timeout.timeout(10) { entered.pop }
    rejection_thread = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        rejection_started << true
        DefunctSite.find(site.id).review!('rejected', User.find(admin_id))
        rejection_finished << true
      end
    end
    Timeout.timeout(10) { rejection_started.pop }
    assert_raises(Timeout::Error) { Timeout.timeout(0.5) { rejection_finished.pop } }

    release << true
    cleanup_thread.value
    rejection_thread.value
    assert script.reload.deleted?
    assert site.reload.rejected?
  ensure
    release << true if release
    cleanup_thread&.join(10)
    rejection_thread&.join(10)
    site&.destroy!
    script&.update_columns(original_script) if original_script
  end
end
