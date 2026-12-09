require 'test_helper'

class SiteApplicationTest < ActiveSupport::TestCase
  test 'text must be present' do
    site_application = SiteApplication.new(text: '', domain_text: 'example.com')

    assert_not site_application.valid?
    assert_includes site_application.errors.attribute_names, :text
  end

  test 'domain_text must be present when set' do
    site_application = SiteApplication.new(text: 'example.com', domain_text: '')

    assert_not site_application.valid?
    assert_includes site_application.errors.attribute_names, :domain_text
  end

  test 'domain_text may be nil for a non-domain application' do
    site_application = SiteApplication.new(text: 'example.com', domain_text: nil)

    assert_predicate site_application, :valid?
  end
end
