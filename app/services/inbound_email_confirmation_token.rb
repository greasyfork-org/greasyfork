require 'base64'
require 'openssl'

class InboundEmailConfirmationToken
  LIFETIME = 1.day
  FORMAT = /\A([1-9a-z][0-9a-z]{0,12})\.([1-9a-z][0-9a-z]{0,6})\.([A-Za-z0-9_-]{43})\z/
  MAX_USER_ID = (2**63) - 1

  def self.generate(user)
    expires_at = (Time.current + LIFETIME).to_i.to_s(36)
    prefix = "#{user.id.to_s(36)}.#{expires_at}"
    "#{prefix}.#{signature(user, prefix)}"
  end

  def self.find(token)
    return if token.blank? || token.length > 2048

    match = FORMAT.match(token)
    # Continue accepting previously issued Rails tokens until they expire.
    return User.find_by_token_for(:inbound_email_confirmation, token) if !match && token.length > 100
    return unless match

    id = match[1].to_i(36)
    expires_at = match[2].to_i(36)
    return if id > MAX_USER_ID || expires_at <= Time.current.to_i || expires_at > (Time.current + LIFETIME).to_i

    user = User.find_by(id:)
    return unless user

    prefix = "#{match[1]}.#{match[2]}"
    user if ActiveSupport::SecurityUtils.secure_compare(match[3], signature(user, prefix))
  end

  def self.signature(user, prefix)
    key = Rails.application.key_generator.generate_key('inbound email confirmation', 32)
    data = [prefix, user.confirmation_token, user.email, user.unconfirmed_email, user.confirmed_at].to_json
    Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', key, data), padding: false)
  end
  private_class_method :signature
end
