require 'test_helper'

class LocalizedRequestTest < ActionDispatch::IntegrationTest
  # Dummy to pretend we're a controller
  def self.before_action(*args); end

  def self.helper_method(*args); end

  include LocalizedRequest

  test 'parse accept-language' do
    assert_equal %w[da en-GB en], parse_accept_language('da, en-gb;q=0.8, en;q=0.7')
  end

  test 'parse accept-language no header' do
    assert_empty parse_accept_language(nil)
  end

  test 'detect locale' do
    top, preferred = detect_locale(nil, 'zu, fr-FR;q=0.8, fr;q=0.7')
    assert_equal 'fr', top.code
    assert_equal 'zu', preferred.code
  end

  test 'preferred user locale takes precedence over accept-language' do
    user = users(:one)
    user.locale = locales(:french)

    top, preferred = detect_locale(user, 'pt')
    assert_equal 'fr', top.code
    assert_nil preferred

    user.locale = nil
    top, preferred = detect_locale(user, 'pt')
    assert_equal 'pt', top.code
    assert_nil preferred
  end

  test 'traditional Chinese locales' do
    top, _preferred = detect_locale(nil, 'zh-MO, fr-FR;q=0.8, fr;q=0.7')
    assert_equal 'zh-TW', top.code
  end

  test 'invalid locale to non-redirect paths' do
    get "/invalidlocale/scripts/#{scripts(:one).id}/code/Name.user.js"
    assert_response :moved_permanently
  end

  test 'sets url locale before authenticating the user' do
    I18n.with_locale(:ja) do
      get "/de/scripts/#{scripts(:one).id}/code/Name.user.js"
      assert_equal :de, I18n.locale
    end
  end
end
