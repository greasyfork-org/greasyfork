class BannedEmailHashCleanupJob
  include Sidekiq::Job

  sidekiq_options queue: 'background', lock: :until_executed, on_conflict: :log, lock_ttl: 1.hour.to_i

  def perform
    BannedEmailHash.where(deleted_at: ..1.year.ago).delete_all
  end
end
