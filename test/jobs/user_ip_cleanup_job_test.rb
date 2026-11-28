require 'test_helper'

class UserIpCleanupJobTest < ActiveSupport::TestCase
  test 'clears each expired IP independently and reindexes current IP changes' do
    travel_to Time.zone.local(2026, 11, 25, 12) do
      old = users(:one)
      old.update_columns(current_sign_in_ip: '192.0.2.1', current_sign_in_at: 1.year.ago,
                         last_sign_in_ip: '192.0.2.2', last_sign_in_at: 2.years.ago)
      mixed = users(:consumer)
      mixed.update_columns(current_sign_in_ip: '192.0.2.3', current_sign_in_at: 1.year.ago + 1.second,
                           last_sign_in_ip: '192.0.2.4', last_sign_in_at: 1.year.ago)
      unknown = users(:geoff)
      unknown.update_columns(current_sign_in_ip: '192.0.2.5', current_sign_in_at: nil,
                             last_sign_in_ip: '192.0.2.6', last_sign_in_at: nil)

      index = mock
      User.stubs(:searchkick_index).returns(index)
      index.expects(:reindex).once.with do |records, **options|
        records.one? && records.first.id == old.id && records.first.search_data[:ip].nil? && options[:mode] == :inline
      end
      UserIpCleanupJob.perform_inline

      old.reload
      assert_nil old.current_sign_in_ip
      assert_nil old.last_sign_in_ip
      assert_equal 1.year.ago, old.current_sign_in_at
      assert_equal 2.years.ago, old.last_sign_in_at
      mixed.reload
      assert_equal '192.0.2.3', mixed.current_sign_in_ip
      assert_nil mixed.last_sign_in_ip
      unknown.reload
      assert_equal '192.0.2.5', unknown.current_sign_in_ip
      assert_equal '192.0.2.6', unknown.last_sign_in_ip
    end
  end

  test 'rolls back IP changes if indexing fails so the job can retry' do
    user = users(:one)
    user.update_columns(current_sign_in_ip: '192.0.2.1', current_sign_in_at: 2.years.ago)

    User.any_instance.expects(:reindex).with(mode: :inline).raises('indexing failed')
    assert_raises(RuntimeError) { UserIpCleanupJob.perform_inline }
    assert_equal '192.0.2.1', user.reload.current_sign_in_ip
  end
end
