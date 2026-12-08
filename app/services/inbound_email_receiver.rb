class InboundEmailReceiver
  def self.receive(source)
    checksum = OpenSSL::Digest::SHA1.hexdigest(source)
    existing = ActionMailbox::InboundEmail.find_by(message_checksum: checksum)
    if existing
      return if existing.delivered?

      raise "Inbound email #{existing.id} is #{existing.status}; delivery must be resolved before accepting a duplicate"
    end

    return if ActionMailbox::InboundEmail.create_and_extract_message_id!(source)

    raise 'Inbound email was concurrently recorded; retry delivery'
  end
end
