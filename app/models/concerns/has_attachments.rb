require 'active_support/concern'

module HasAttachments
  extend ActiveSupport::Concern

  ALLOWED_CONTENT_TYPES = %w[image/png image/jpeg image/gif image/webp].freeze
  TEXT_CONTENT_TYPES = %w[text/plain text/x-log application/json].freeze
  TEXT_EXTENSIONS = {
    'txt' => 'text/plain',
    'log' => 'text/x-log',
    'json' => 'application/json',
  }.freeze

  class_methods do
    # This is an association macro, named to match Rails' has_many/has_one APIs.
    # rubocop:disable-next Naming/PredicatePrefix
    def has_attachments(allow_text_attachments: false)
      @allows_text_attachments = allow_text_attachments
      has_many_attached :attachments

      if allow_text_attachments
        validates :attachments,
                  content_type: { in: ALLOWED_CONTENT_TYPES + TEXT_CONTENT_TYPES, spoofing_protection: :file },
                  size: { less_than: Rails.configuration.screenshot_max_size },
                  limit: { max: Rails.configuration.screenshot_max_count }
        validate :attachments_have_valid_text_types
        validate :json_attachments_are_valid
        validate :image_attachments_are_processable
      else
        validates :attachments,
                  content_type: ALLOWED_CONTENT_TYPES,
                  size: { less_than: Rails.configuration.screenshot_max_size },
                  limit: { max: Rails.configuration.screenshot_max_count },
                  processable_file: true
      end
    end

    def allows_text_attachments?
      @allows_text_attachments || false
    end

    def attachment_accept_types
      types = ALLOWED_CONTENT_TYPES
      types += TEXT_CONTENT_TYPES + TEXT_EXTENSIONS.keys.map { |extension| ".#{extension}" } if allows_text_attachments?
      types
    end
  end

  def attachments_have_valid_text_types
    attachments.each do |attachment|
      next if ALLOWED_CONTENT_TYPES.include?(attachment.blob.content_type)

      extension = attachment.filename.extension&.downcase
      expected_content_type = TEXT_EXTENSIONS[extension]
      next if expected_content_type == attachment.blob.content_type

      errors.add(:attachments, I18n.t('attachments.invalid_text_attachment'))
    end
  end

  def json_attachments_are_valid
    attachments.each_with_index do |attachment, index|
      next unless attachment.filename.extension&.casecmp?('json')

      JSON.parse(attachment_contents(attachment, index), max_nesting: 100)
    rescue JSON::ParserError
      errors.add(:attachments, I18n.t('attachments.invalid_text_attachment'))
    end
  end

  def image_attachments_are_processable
    changes = attachment_changes['attachments']
    return unless changes.respond_to?(:attachables) && changes.respond_to?(:blobs)

    analyzer_class = if ActiveStorage.variant_processor == :vips
                       ActiveStorageValidations::Analyzer::ImageAnalyzer::Vips
                     else
                       ActiveStorageValidations::Analyzer::ImageAnalyzer::ImageMagick
                     end

    # The gem's collection validator cannot skip individual text attachments.
    changes.attachables.zip(changes.blobs).each do |attachable, blob|
      next unless ALLOWED_CONTENT_TYPES.include?(blob.content_type)
      next if analyzer_class.new(attachable).metadata.present?

      errors.add(:attachments, :file_not_processable)
    end
  end

  def attachment_contents(attachment, index)
    attachable = attachment_changes['attachments']&.attachables&.[](index)
    io = if attachable.is_a?(Hash)
           attachable.fetch(:io)
         elsif attachable.respond_to?(:tempfile)
           attachable.tempfile
         elsif attachable.respond_to?(:read)
           attachable
         end
    return attachment.blob.download unless io

    io.rewind if io.respond_to?(:rewind)
    io.read
  ensure
    io.rewind if io.respond_to?(:rewind)
  end
end
