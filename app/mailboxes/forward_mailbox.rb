class ForwardMailbox < ApplicationMailbox
  def process
    InboundEmailMailer.forward(inbound_email).deliver_now
  end
end
