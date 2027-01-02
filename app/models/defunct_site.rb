require 'addressable/uri'

class DefunctSite < ApplicationRecord
  VALID_HOST = /\A(?=.{1,253}\z)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/i

  belongs_to :suggester, class_name: 'User', optional: true
  belongs_to :reviewer, class_name: 'User', optional: true
  has_many :notifications, as: :item, dependent: :destroy

  enum :status, { pending: 0, accepted: 1, rejected: 2 }

  normalizes :domain, with: ->(domain) { normalize_domain(domain) }

  validates :domain, presence: true, length: { maximum: 150 }
  validate :domain_must_be_matchable, if: -> { domain.present? }

  def scripts
    Script.not_deleted.joins(:site_applications).where(site_applications: { domain_text: domain }).distinct
  end

  def self.accepted_domains
    accepted.select(:domain)
  end

  def self.normalize_domain(value)
    value = value.strip
    return value if value.exclude?('://') && value.include?('@')

    url = if value.match?(%r{\A[a-z][a-z0-9+.-]*://}i)
            value
          elsif value.start_with?('//')
            "https:#{value}"
          else
            "https://#{value}"
          end
    host = Addressable::URI.parse(url).normalized_host&.delete_suffix('.')
    return value unless host&.match?(VALID_HOST)

    MatchUri.get_tld_plus_1(host)
  rescue Addressable::URI::InvalidURIError
    value
  end

  def self.suggest!(domain, suggester)
    transaction do
      site = create_or_find_by!(domain:) { |record| record.suggester = suggester }
      created = site.previously_new_record?
      site.with_lock do
        if !created && (site.pending? || site.accepted? || site.reviewed_at > 1.year.ago)
          site.errors.add(:domain, I18n.t('defunct_sites.already_suggested'))
          raise ActiveRecord::RecordInvalid, site
        end
        unless site.scripts.exists?
          site.errors.add(:domain, I18n.t('defunct_sites.no_scripts'))
          raise ActiveRecord::RecordInvalid, site
        end
        site.update!(status: :pending, suggester:, reviewer: nil, reviewed_at: nil, cleanup_finished_at: nil, created_at: Time.current) unless created
        site
      end
    end
  end

  def review!(status, reviewer)
    raise ArgumentError, 'Invalid review status' unless %w[accepted rejected].include?(status)

    authors = with_lock do
      raise ActiveRecord::RecordInvalid, self unless pending? || (accepted? && status == 'rejected')

      update!(status:, reviewer:, reviewed_at: Time.current)
      accepted? ? User.joins(:authors).where(authors: { script_id: scripts.select(:id) }).distinct.to_a : []
    end

    return if authors.empty?

    UserNotificationService.notify_users(authors, item: self, notification_type: Notification::NOTIFICATION_TYPE_DEFUNCT_SITE) do |user, locale|
      DefunctSiteMailer.notify(self, user, locale).deliver_later
    end
  end

  private

  def domain_must_be_matchable
    return if domain.match?(VALID_HOST) && MatchUri.get_tld_plus_1(domain) == domain

    errors.add(:domain, I18n.t('defunct_sites.invalid_domain'))
  end
end
