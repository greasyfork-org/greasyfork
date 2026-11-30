require 'test_helper'
require 'tmpdir'

class PerformanceLoggingTest < ActiveSupport::TestCase
  test 'appends binary and UTF-8 URLs without converting their bytes' do
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, 'log'))
      Rails.stubs(:root).returns(Pathname.new(dir))
      original_internal_encoding = Encoding.default_internal
      Encoding.default_internal = Encoding::UTF_8

      begin
        binary_url = "https://example.test/\xE6\x97\xA5".b
        utf8_url = "https://example.test/\u65E5"

        assert_equal :binary_result, PerformanceLogging.log_elasticsearch('Script search', data: binary_url) { :binary_result }
        assert_equal :utf8_result, PerformanceLogging.log_elasticsearch('User search', data: utf8_url) { :utf8_result }

        lines = File.binread(File.join(dir, 'log', 'elasticsearch.log')).lines
        assert_equal 2, lines.length
        assert_match(/,Script search,[^,]+,#{Regexp.escape(binary_url)}\n\z/n, lines.first)
        assert_match(/,User search,[^,]+,#{Regexp.escape(utf8_url.b)}\n\z/n, lines.last)
      ensure
        Encoding.default_internal = original_internal_encoding
      end
    end
  end
end
