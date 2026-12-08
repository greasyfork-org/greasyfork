class ConfirmationMailbox < ApplicationMailbox
  ADDRESS = 'confirm@greasyfork.org'.freeze

  def self.enabled?
    ApplicationSettings['inbound_confirmation_enabled'] == true
  end

  def self.addressed_to_confirmation?(mail)
    delivered_to = mail.header.fields.find { |field| field.name.casecmp?('Delivered-To') }
    return delivered_to.value.to_s.strip.casecmp?(ADDRESS) if delivered_to

    mail.recipients.to_a.any? { |address| address.casecmp?(ADDRESS) }
  end

  def process
    # Postfix/Rspamd must reject mail to this envelope recipient unless DMARC passes.
    unless delivered_to_confirmation? && valid_sender?
      Rails.logger.warn('Inbound email confirmation rejected: invalid recipient or sender')
      return
    end

    token = mail.subject.to_s.strip
    user = User.find_by_token_for(:inbound_email_confirmation, token) if token.length <= 2048
    unless user
      Rails.logger.warn('Inbound email confirmation rejected: invalid or expired token')
      return
    end

    user.with_lock do
      target_email = user.pending_reconfirmation? ? user.unconfirmed_email : user.email
      valid_token = User.where(id: user.id).find_by_token_for(:inbound_email_confirmation, token)
      unless valid_token && user.awaiting_email_confirmation? && target_email.present? && target_email.casecmp?(mail.from.first)
        Rails.logger.warn('Inbound email confirmation rejected: token or sender does not match pending confirmation')
        next
      end

      Rails.logger.warn("Inbound email confirmation failed for user #{user.id}") unless user.confirm
    end
  end

  private

  def delivered_to_confirmation?
    delivered_to = mail.header.fields.find { |field| field.name.casecmp?('Delivered-To') }
    delivered_to && delivered_to.value.to_s.strip.casecmp?(ADDRESS)
  end

  def valid_sender?
    raw_headers = inbound_email.source.split(/\r?\n\r?\n/, 2).first
    # Mail collapses duplicate From headers; reject them before parsing.
    return false unless raw_headers.scan(/^From:/i).one?

    from_fields = mail.header.fields.select { |field| field.name.casecmp?('From') }
    from_fields.one? && mail.from&.one?
  end
end
