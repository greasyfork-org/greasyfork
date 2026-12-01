class InboundEmailMailer < ApplicationMailer
  def forward(inbound_email)
    original = inbound_email.mail
    attachments['message.eml'] = { mime_type: 'message/rfc822', content: inbound_email.source }

    message = mail(
      to: ApplicationSettings.fetch('inbound_email_forward_to'),
      reply_to: original.reply_to.presence || original.from,
      subject: "Fwd: #{original.subject}"
    ) do |format|
      format.text { render plain: 'The original message is attached.' }
    end
    message.smtp_envelope_from = 'postmaster@mail.greasyfork.org'
    message
  end
end
