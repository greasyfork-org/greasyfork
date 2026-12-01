class ApplicationMailbox < ActionMailbox::Base
  routing all: :forward
end
