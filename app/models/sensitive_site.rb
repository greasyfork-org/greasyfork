class SensitiveSite < ApplicationRecord
  SUGGESTION_MIN_SENSITIVE_SCRIPTS = 2
  # Keeps out general purpose sites that only happen to have a few adult scripts.
  SUGGESTION_MIN_SENSITIVE_RATIO = 0.5

  Suggestion = Data.define(:domain, :unmarked_count, :total_count)

  normalizes :domain, with: ->(domain) { domain.strip.downcase }

  validates :domain, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 150 }
  validate :domain_must_be_matchable, if: -> { domain.present? }

  def self.scripts_for(domains)
    Script.not_deleted
          .joins(:site_applications)
          .where(site_applications: { domain_text: domains })
  end

  # Hash of domain to count. Domains without any scripts are omitted.
  def self.script_counts
    scripts_for(select(:domain)).group('site_applications.domain_text').distinct.count(:id)
  end

  # Hash of domain to count. Domains without any unmarked scripts are omitted.
  def self.unmarked_script_counts
    scripts_for(select(:domain)).where(sensitive: false).group('site_applications.domain_text').distinct.count(:id)
  end

  # Domains that aren't sensitive sites yet, but whose scripts are mostly marked as sensitive.
  def self.suggestions(limit: 50)
    sensitive_count = 'COUNT(DISTINCT CASE WHEN scripts.sensitive THEN scripts.id END)'
    total_count = 'COUNT(DISTINCT scripts.id)'

    # tld_extra domains are generated from wildcards like example.* and mostly aren't real sites.
    applies_tos = ScriptAppliesTo.joins(:script).merge(Script.not_deleted).where(tld_extra: false)

    applies_tos
      .joins(:site_application)
      .merge(SiteApplication.domain.where.not(domain_text: select(:domain)))
      .where(site_application_id: applies_tos.where(scripts: { sensitive: true }).select(:site_application_id))
      .group('site_applications.domain_text')
      .having("#{sensitive_count} >= ? AND #{sensitive_count} >= #{total_count} * ?", SUGGESTION_MIN_SENSITIVE_SCRIPTS, SUGGESTION_MIN_SENSITIVE_RATIO)
      .order(Arel.sql("#{total_count} - #{sensitive_count} DESC, site_applications.domain_text"))
      .limit(limit)
      .pluck('site_applications.domain_text', Arel.sql("#{total_count} - #{sensitive_count}"), Arel.sql(total_count))
      .map { |domain, unmarked_count, total| Suggestion.new(domain:, unmarked_count:, total_count: total) }
  end

  def unmarked_scripts
    Script.where(id: self.class.scripts_for(domain).where(sensitive: false).select(:id))
  end

  private

  # Scripts' applies-to domains are reduced to the registrable domain, so nothing else would ever match.
  def domain_must_be_matchable
    return if domain.include?('.') && domain.match?(JsParser::VALID_DOMAIN_REGEXP) && domain.exclude?('*') && MatchUri.get_tld_plus_1(domain) == domain

    errors.add(:domain, 'must be a domain without a protocol, path, or subdomain (e.g. example.com)')
  end
end
