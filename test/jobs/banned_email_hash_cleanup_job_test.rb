require 'test_helper'

class BannedEmailHashCleanupJobTest < ActiveSupport::TestCase
  test 'is scheduled daily at midnight' do
    config = YAML.safe_load_file(Rails.root.join('config/sidekiq.yml'), permitted_classes: [Symbol])
    assert_equal '0 0 0 * * *', config.fetch(:scheduler).fetch(:schedule).fetch('banned_email_hash_cleanup_job').fetch('cron')
  end

  test 'deletes hashes at least one year old' do
    travel_to Time.zone.local(2026, 11, 25, 12) do
      old = BannedEmailHash.create!(email_hash: 'old', deleted_at: 1.year.ago - 1.second)
      boundary = BannedEmailHash.create!(email_hash: 'boundary', deleted_at: 1.year.ago)
      recent = BannedEmailHash.create!(email_hash: 'recent', deleted_at: 1.year.ago + 1.second)

      BannedEmailHashCleanupJob.perform_inline

      assert_not BannedEmailHash.exists?(old.id)
      assert_not BannedEmailHash.exists?(boundary.id)
      assert BannedEmailHash.exists?(recent.id)
    end
  end
end
