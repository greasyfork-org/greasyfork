require 'test_helper'

class HelpControllerTest < ActionDispatch::IntegrationTest
  test 'dead site reporting is linked from miscellaneous, not the main menu' do
    get help_path(locale: :en)
    assert_response :success

    miscellaneous = response.parsed_body.css('h2').find { |heading| heading.text == 'Miscellaneous' }
    assert_not_nil miscellaneous
    assert_select miscellaneous.next_element, "a[href='#{defunct_sites_path(locale: :en)}']", text: I18n.t('help.report_dead_site')
    assert_select "#site-nav a[href='#{defunct_sites_path(locale: :en)}'], #mobile-nav a[href='#{defunct_sites_path(locale: :en)}']", count: 0
  end

  test 'rules page loads' do
    get help_rules_path(locale: :en)

    assert_response :success
  end

  test 'allowed markup documents list and table formatting' do
    get help_allowed_markup_path(locale: :en)
    assert_response :success

    elements = response.parsed_body.css('#help-allowed-elements li').map { |element| element.text.squish }
    assert_includes elements, '<ol start>'
    assert_includes elements, '<th align>'
    assert_includes elements, '<td align>'
    assert_includes response.parsed_body.css('#help-allowed-styles li').map(&:text), 'text-align'
  end
end
