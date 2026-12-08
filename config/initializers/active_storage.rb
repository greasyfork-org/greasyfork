# Attachment callbacks and blob analysis can touch models while other processes update them, causing MariaDB error 1020.
# Generally we want the touching because it will invalidate caches, but for some models we don't have caching, so get rid
# of the nuisance there.
module AttachmentTouchSuppression
  MODELS = %w[ActionMailbox::InboundEmail].freeze

  def self.without_touches(&block)
    MODELS.reduce(block) do |inner, model|
      -> { model.constantize.no_touching(&inner) }
    end.call
  end

  def touch(...)
    AttachmentTouchSuppression.without_touches { super }
  end

  def purge(...)
    AttachmentTouchSuppression.without_touches { super }
  end

  def purge_later(...)
    AttachmentTouchSuppression.without_touches { super }
  end
end

ActiveSupport.on_load(:active_storage_attachment) do
  prepend AttachmentTouchSuppression

  around_save(prepend: true) { |_attachment, block| AttachmentTouchSuppression.without_touches(&block) }
  around_destroy(prepend: true) { |_attachment, block| AttachmentTouchSuppression.without_touches(&block) }
end

Rails.application.config.to_prepare do
  ActiveStorage::AnalyzeJob.retry_on ActiveRecord::StatementInvalid, wait: 2.seconds, attempts: 5
  ActiveStorage::PurgeJob.retry_on ActiveRecord::StatementInvalid, wait: 2.seconds, attempts: 5
end
