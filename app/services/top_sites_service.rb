class TopSitesService
  SCRIPT_SUBSETS = [:greasyfork, :sleazyfork, :all].freeze

  class << self
    # Returns a hash, key: site name, value: hash with keys installs, scripts
    def get_by_sites(script_subset:, locale_id: nil, user_id: nil, **cache_options)
      return CachingService.cache_with_log("scripts/get_by_sites/#{script_subset}/#{locale_id}/#{user_id}", cache_options) do
        filter_clauses = script_filter_clauses(script_subset:, locale_id:, user_id:)
        next {} if filter_clauses.nil?

        sql = <<~SQL.squish
          SELECT
            domain_text, SUM(daily_installs) install_count, COUNT(s.id) script_count
          FROM script_applies_tos
          JOIN scripts s ON script_id = s.id
          JOIN site_applications on site_applications.id = site_application_id
          WHERE
            domain_text IS NOT NULL
            AND blocked = 0
            AND script_type = 1
            AND delete_type IS NULL
            AND !tld_extra
            #{filter_clauses}
          GROUP BY domain_text
          ORDER BY domain_text
        SQL
        Rails.logger.warn('Loading by_sites') if Greasyfork::Application.config.log_cache_misses
        by_sites = Script.connection.select_rows(sql)
        all_sites = all_sites_count(script_subset:, locale_id:, user_id:, force: cache_options[:force]).values.to_a
        Rails.logger.warn('Combining by_sites and all_sites') if Greasyfork::Application.config.log_cache_misses
        # combine with "All sites" number
        a = ([[nil] + all_sites] + by_sites)
        rv = a.to_h { |key, install_count, script_count| [key, { installs: install_count.to_i, scripts: script_count.to_i }] }
        accepted_defunct_domains = DefunctSite.accepted_domains.pluck(:domain)
        rv = rv.except(*accepted_defunct_domains)

        # We also write a cache key for each individual site as just reading the the full list from redis takes ~50ms,
        # and we want to avoid that for scripts/show.
        Rails.cache.write_multi(rv.to_h { |site, stats| [site_script_count_cache_key(site:, script_subset:), stats[:scripts]] }) if locale_id.nil? && user_id.nil?

        rv
      end
    end

    def get_top_by_sites(script_subset:, locale_id: nil, user_id: nil)
      return CachingService.cache_with_log("scripts/get_top_by_sites/#{script_subset}/#{locale_id}/#{user_id}") do
        get_by_sites(script_subset:, locale_id:, user_id:).sort { |a, b| b[1][:installs] <=> a[1][:installs] }.first(10)
      end
    end

    def all_sites_count(script_subset: :all, locale_id: nil, user_id: nil, force: false)
      return CachingService.cache_with_log("all_sites_count/#{script_subset}/#{locale_id}/#{user_id}", expires_in: 10.minutes, force:) do
        filter_clauses = script_filter_clauses(script_subset:, locale_id:, user_id:)
        next {} if filter_clauses.nil?

        sql = <<~SQL.squish
          SELECT
            sum(daily_installs) install_count, count(distinct s.id) script_count
          FROM scripts s
          WHERE
            script_type = 1
            AND delete_type is null
            #{filter_clauses}
            AND NOT EXISTS (SELECT * FROM script_applies_tos WHERE script_id = s.id)
        SQL
        Script.connection.select_all(sql).first
      end
    end

    # Returns a Hash of site name to script count.
    def script_counts_for_sites(sites:, script_subset:)
      values = Rails.cache.read_multi(*sites.map { |site| site_script_count_cache_key(site:, script_subset:) })
      sites.index_with { |site| values[site_script_count_cache_key(site:, script_subset:)] || 0 }
    end

    def site_script_count_cache_key(site:, script_subset:)
      "site_script_count/#{script_subset}/#{site}"
    end

    def refresh!
      (Locale.ui_available.pluck(:id) + [nil]).each do |locale_id|
        SCRIPT_SUBSETS.each do |script_subset|
          TopSitesService.get_by_sites(script_subset:, locale_id:, force: true)
        end
      end
    end

    private

    # This will return nil if we know there will be no results (e.g. user without scripts)
    def script_filter_clauses(script_subset:, locale_id:, user_id:)
      subset_clause = case script_subset
                      when :greasyfork
                        'AND `sensitive` = false'
                      when :sleazyfork
                        'AND `sensitive` = true'
                      end
      if locale_id
        locale_script_ids = LocalizedScriptAttribute.where(locale_id:).distinct.pluck(:script_id)
        return nil if locale_script_ids.empty?

        locale_clause = "AND s.id IN (#{locale_script_ids.join(',')})"
      end
      if user_id
        user_script_ids = User.find(user_id).script_ids
        return nil if user_script_ids.empty?

        user_clause = ("AND s.id IN (#{user_script_ids.join(',')})" if user_id)
      end
      [subset_clause, locale_clause, user_clause].compact.join(' ')
    end
  end
end
