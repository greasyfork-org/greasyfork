require 'test_helper'

class LocaleResetTest < ActiveSupport::TestCase
  # It has no test_ methods, so it only runs when the test below runs it.
  class NextTest < ActiveSupport::TestCase
    def check_locale
      assert_equal I18n.default_locale, I18n.locale
      assert_equal 'en', Pagy::I18n.locale
    end
  end

  test 'a test starts in the default locale, whatever an earlier test left behind' do
    # What a page in French leaves behind.
    Pagy::I18n.locale = 'fr'
    result = I18n.with_locale(:fr) { NextTest.new('check_locale').run }

    assert_predicate result, :passed?, result.failures.join("\n")
  end
end
