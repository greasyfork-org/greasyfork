# Delivery failure notices for our own outgoing mail (sent from noreply@) aren't worth forwarding.
class DiscardedMailbox < ApplicationMailbox
  def self.discard?(mail)
    mail.bounced? || null_sender?(mail)
  end

  def self.null_sender?(mail)
    return false unless mail[:return_path]

    ['', 'MAILER-DAEMON'].include?(mail[:return_path].value.to_s.delete('<>').strip.upcase)
  end

  def process
    # Intentionally nothing; the message is marked delivered and incinerated later.
  end
end
