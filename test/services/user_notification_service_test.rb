require 'test_helper'

class UserNotificationServiceTest < ActiveSupport::TestCase
  test 'uses the preferred locale or a valid fallback for notifications' do
    user = users(:one)
    user.locale = locales(:french)
    assert_equal 'fr', UserNotificationService.locale_for(user, backup_locale: locales(:portuguese))

    user.locale = nil
    assert_equal 'pt', UserNotificationService.locale_for(user, backup_locale: locales(:portuguese))
    assert_equal :en, UserNotificationService.locale_for(user, backup_locale: locales(:zulu))
    assert_equal :en, UserNotificationService.locale_for(user)
  end
end
