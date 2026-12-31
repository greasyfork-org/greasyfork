class SensitiveSite < ApplicationRecord
  normalizes :domain, with: ->(domain) { domain.strip.downcase }

  validates :domain, presence: true, uniqueness: { case_sensitive: false }, length: { maximum: 150 }
  validate :domain_must_be_matchable, if: -> { domain.present? }

  # Scripts that apply to one of these domains but aren't marked as sensitive.
  def self.unmarked_scripts_for(domains)
    Script.not_deleted
          .where(sensitive: false)
          .joins(:site_applications)
          .where(site_applications: { domain_text: domains })
  end

  # Hash of domain to count. Domains without any unmarked scripts are omitted.
  def self.unmarked_script_counts
    unmarked_scripts_for(select(:domain)).group('site_applications.domain_text').distinct.count(:id)
  end

  def unmarked_scripts
    Script.where(id: self.class.unmarked_scripts_for(domain).select(:id))
  end

  private

  # Scripts' applies-to domains are reduced to the registrable domain, so nothing else would ever match.
  def domain_must_be_matchable
    return if domain.include?('.') && domain.match?(JsParser::VALID_DOMAIN_REGEXP) && domain.exclude?('*') && MatchUri.get_tld_plus_1(domain) == domain

    errors.add(:domain, 'must be a domain without a protocol, path, or subdomain (e.g. example.com)')
  end
end
