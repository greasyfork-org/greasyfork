require 'test_helper'

class HelpControllerTest < ActionDispatch::IntegrationTest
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
