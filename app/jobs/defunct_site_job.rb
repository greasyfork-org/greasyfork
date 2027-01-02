class DefunctSiteJob
  include Sidekiq::Job

  sidekiq_options queue: 'low', lock: :until_executed, on_conflict: :log, lock_ttl: 1.hour.to_i

  def perform
    cutoff = 1.week.ago
    mature = DefunctSite.accepted.where(reviewed_at: ..cutoff)
    mature.where(cleanup_finished_at: nil).find_each do |suggestion|
      suggestion.scripts.includes(script_applies_tos: :site_application).find_each do |script|
        script.with_lock do
          next if script.deleted?

          applications = script.script_applies_tos.reload
          next if applications.empty? || applications.any? { |application| !application.domain? }

          domains = applications.map(&:domain_text).uniq
          sites = DefunctSite.where(domain: domains).order(:id).lock.to_a
          next unless sites.size == domains.size && sites.all? { |site| site.accepted? && site.reviewed_at <= cutoff }

          script.delete_type = 'keep'
          script.delete_reason = "Sites no longer exist: #{domains.sort.join(', ')}"
          script.save!(validate: false)
        end
      end
      DefunctSite.where(id: suggestion.id, status: :accepted, reviewed_at: suggestion.reviewed_at, cleanup_finished_at: nil)
                 .update_all(cleanup_finished_at: Time.current, updated_at: Time.current)
    end
  end
end
