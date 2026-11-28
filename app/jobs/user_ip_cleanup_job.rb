class UserIpCleanupJob
  include Sidekiq::Job

  sidekiq_options queue: 'background', lock: :until_executed, on_conflict: :log, lock_ttl: 1.hour.to_i

  def perform
    cutoff = 1.year.ago
    User.where.not(current_sign_in_ip: nil).where(current_sign_in_at: ..cutoff)
        .or(User.where.not(last_sign_in_ip: nil).where(last_sign_in_at: ..cutoff))
        .limit(10_000)
        .find_each do |user|
      user.with_lock(requires_new: true) do
        attributes = {}
        attributes[:current_sign_in_ip] = nil if user.current_sign_in_ip && user.current_sign_in_at && user.current_sign_in_at <= cutoff
        attributes[:last_sign_in_ip] = nil if user.last_sign_in_ip && user.last_sign_in_at && user.last_sign_in_at <= cutoff
        next if attributes.empty?

        user.update_columns(attributes)
        user.reindex(mode: :inline) if attributes.key?(:current_sign_in_ip)
      end
    end
  end
end
