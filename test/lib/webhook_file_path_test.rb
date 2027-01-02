require 'test_helper'

class WebhookFilePathTest < ActiveSupport::TestCase
  test 'url forms' do
    assert_equal ['test.user.js'], WebhookFilePath.url_forms('test.user.js').uniq
    assert_equal ['a/A & B(1).js', 'a/A%20&%20B(1).js', 'a/A%20%26%20B%281%29.js', 'a/A%20%26%20B(1).js'], WebhookFilePath.url_forms('a/A & B(1).js').uniq
    assert_includes WebhookFilePath.url_forms('脚本 1.js'), '脚本%201.js'
  end

  test 'path from url' do
    assert_equal '脚本/A+B 100%.js', WebhookFilePath.from_url('%E8%84%9A%E6%9C%AC/A+B%20100%.js')
    assert_equal '%FF.js', WebhookFilePath.from_url('%FF.js')
  end
end
