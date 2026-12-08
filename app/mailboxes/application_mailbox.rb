class ApplicationMailbox < ActionMailbox::Base
  routing ->(inbound_email) { DiscardedMailbox.discard?(inbound_email.mail) } => :discarded
  routing ->(inbound_email) { ConfirmationMailbox.addressed_to_confirmation?(inbound_email.mail) && ConfirmationMailbox.enabled? } => :confirmation
  routing all: :forward
end
