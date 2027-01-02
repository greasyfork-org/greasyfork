require 'addressable/uri'

# Webhooks list changed files by their plain path, but sync URLs are usually copied from the browser, where the path is
# percent-encoded.
class WebhookFilePath
  # Everyone encodes spaces and non-ASCII characters, but there is no agreement on punctuation. This is what is left as is.
  UNENCODED_PUNCTUATION = [
    '',
    "!*'()", # encodeURIComponent, raw.githubusercontent.com
    "!*'()$&+,;=:@", # Everything a path allows - links on github.com and gitlab.com
  ].freeze

  # All the forms the path can have in a URL.
  def self.url_forms(path)
    # Some people only encode the spaces.
    [path, path.gsub(' ', '%20')] + UNENCODED_PUNCTUATION.map { |punctuation| Addressable::URI.encode_component(path, "A-Za-z0-9\\-._~/#{Regexp.escape(punctuation)}") }
  end

  # The plain path for a path taken from a URL.
  def self.from_url(path)
    decoded = Addressable::URI.unencode_component(path)
    decoded.valid_encoding? ? decoded : path
  end
end
