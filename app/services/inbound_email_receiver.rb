class InboundEmailReceiver
  def self.receive(source)
    retries = 0
    begin
      receive_once(source)
    rescue ActiveRecord::StatementInvalid, Mysql2::Error => e
      mysql_error = e.is_a?(Mysql2::Error) ? e : e.cause
      raise unless mysql_error.is_a?(Mysql2::Error) && mysql_error.error_number == 1020
      raise if ActionMailbox::InboundEmail.lease_connection.transaction_open?

      retries += 1
      raise if retries >= 3

      Rails.logger.warn("Retrying inbound email after MySQL error 1020 (attempt #{retries + 1})")
      sleep((0.05 * (2**(retries - 1))) + (rand * 0.1))
      retry
    end
  end

  def self.receive_once(source)
    checksum = OpenSSL::Digest::SHA1.hexdigest(source)
    existing = ActionMailbox::InboundEmail.find_by(message_checksum: checksum)
    if existing
      return if existing.delivered?

      raise "Inbound email #{existing.id} is #{existing.status}; delivery must be resolved before accepting a duplicate"
    end

    return if ActionMailbox::InboundEmail.create_and_extract_message_id!(source)

    raise 'Inbound email was concurrently recorded; retry delivery'
  end
  private_class_method :receive_once
end
