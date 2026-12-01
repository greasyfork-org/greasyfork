class ApplicationMailbox < ActionMailbox::Base
  routing ->(inbound_email) { DiscardedMailbox.discard?(inbound_email.mail) } => :discarded
  routing all: :forward
end
