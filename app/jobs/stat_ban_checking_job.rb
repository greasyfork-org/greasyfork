require 'google_analytics'

class StatBanCheckingJob
  include Sidekiq::Job

  MIN_DISCREPANCY_MULTIPLIER = 3
  MIN_INSTALL_COUNT = 100
  DAYS_AGO_TO_CHECK = [1, 2].freeze

  sidekiq_options queue: 'background', lock: :until_executed, on_conflict: :log, lock_ttl: 1.hour.to_i

  def perform
    discrepancies = nil
    date = nil
    DAYS_AGO_TO_CHECK.each do |days_ago|
      date = days_ago.days.ago.to_date
      discrepancies = self.class.find_discrepancy_data(date, limit_to_script_ids: discrepancies&.map(&:first))
    end
    script_ids = discrepancies.map(&:first)
    Rails.logger.info("Found discrepancies for #{script_ids}")

    already_actively_banned_script_ids = StatBan.active.where(script_id: script_ids).pluck(:script_id)
    Rails.logger.info("Already banned script IDs: #{already_actively_banned_script_ids}")
    script_ids -= already_actively_banned_script_ids

    discrepancies.each do |script_id, gf_installs, ga_installs, ratio|
      next unless script_ids.include?(script_id)

      description = "#{date}: GF #{gf_installs} vs. GA #{ga_installs} installs (#{ratio}x)"
      StatBan.add_next_ban!(script_id, description:)
    end
  end

  def self.find_discrepancies(date, limit_to_script_ids: nil, min_discrepancy_multiplier: MIN_DISCREPANCY_MULTIPLIER, min_install_count: MIN_INSTALL_COUNT)
    find_discrepancy_data(date, limit_to_script_ids:, min_discrepancy_multiplier:, min_install_count:).map(&:first)
  end

  def self.find_discrepancy_data(date, limit_to_script_ids: nil, min_discrepancy_multiplier: MIN_DISCREPANCY_MULTIPLIER, min_install_count: MIN_INSTALL_COUNT)
    install_data = combined_install_data(date, limit_to_script_ids:, min_install_count:)
    install_data.select { |_script_id, _gf_installs, _ga_installs, ratio| ratio && ratio > min_discrepancy_multiplier }
  end

  def self.combined_install_data(date, limit_to_script_ids: nil, min_install_count: MIN_INSTALL_COUNT)
    return [] if limit_to_script_ids == []

    gf_install_data = Script.connection.select_rows("select script_id, installs from install_counts where install_date = '#{date}' #{"AND script_id IN (#{limit_to_script_ids.join(',')})" if limit_to_script_ids} group by script_id order by installs").to_h
    gf_daily_install_data = Script.connection.select_rows("SELECT script_id, COUNT(*) FROM daily_install_counts WHERE DATE(install_date) = '#{date}' #{"AND script_id IN (#{limit_to_script_ids.join(',')})" if limit_to_script_ids} GROUP BY script_id").to_h
    gf_install_data.merge!(gf_daily_install_data) { |_key, gf_v, daily_v| gf_v || daily_v }
    gf_install_data.select! { |_script_id, installs| installs >= min_install_count }

    ga_stats = ga_install_data(date)

    gf_install_data.map { |script_id, installs| [script_id, installs, ga_stats[script_id], ga_stats[script_id] ? installs.fdiv(ga_stats[script_id]) : nil] }
  end

  def self.ga_install_data(date)
    gf_install_data = GoogleAnalytics.report_installs(date)
    sf_install_data = GoogleAnalytics.report_installs(date, site: :sleazyfork)
    gf_install_data.merge(sf_install_data) { |_key, gf_v, sf_v| gf_v + sf_v }
  end
end
