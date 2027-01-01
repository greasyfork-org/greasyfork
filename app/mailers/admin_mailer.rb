class AdminMailer < ApplicationMailer
  def hot_process(hostname, pids, threshold)
    recipients = User.administrators.pluck(:email)
    raise 'No administrator email recipients for high-CPU alert' if recipients.empty?

    mail(to: recipients, subject: "High CPU Puma process on #{hostname}") do |format|
      format.text do
        render plain: "Puma process(es) #{pids.join(', ')} on #{hostname} exceeded #{threshold}% CPU in a sample. " \
                      'Check that the PIDs still refer to the same processes before inspecting them.'
      end
    end
  end

  def delete_confirm(item, private_reason)
    mail(to: User.administrators.pluck(:email), subject: 'Script auto-deleted') do |format| # rubocop:disable Rails/I18nLocaleTexts
      format.text do
        if item.is_a?(Script)
          render plain: "Script '#{item.default_name}' (#{script_url(item, locale: nil)}) has been automatically deleted: #{private_reason}."
        else
          render plain: "User '#{item.name}' (#{user_url(item, locale: nil)})' has been automatically deleted: #{private_reason}."
        end
      end
    end
  end
end
