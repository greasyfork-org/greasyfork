require 'test_helper'

class HeadingOrderTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'the most visited pages do not skip heading levels' do
    stub_es(Script)
    [
      script_path(scripts(:one), locale: :en),
      scripts_path(locale: :en),
      user_path(users(:one), locale: :en),
    ].each do |path|
      assert_heading_order(path)
    end
  end

  test 'public pages do not skip heading levels' do
    [
      root_path(locale: :en),
      search_path(locale: :en),
      new_user_session_path(locale: :en),
      help_path(locale: :en),
      help_antifeatures_path(locale: :en),
      help_code_rules_path(locale: :en),
      help_external_scripts_path(locale: :en),
      help_installing_user_scripts_path(locale: :en),
      help_user_js_conversions_path(locale: :en),
    ].each do |path|
      assert_heading_order(path)
    end
  end

  test 'the sign-in settings page does not skip heading levels' do
    sign_in users(:one)
    assert_heading_order(user_edit_sign_in_path(locale: :en))
  end

  test 'the home page keeps its install steps under the welcome heading' do
    get root_path(locale: :en)
    assert_response :ok

    assert_equal 4, response.parsed_body.css('#home-step-1 h3, #home-step-2 h3, #home-step-3 h3, section:not([id]) > h3').count
  end

  private

  def assert_heading_order(path)
    get path
    assert_response :ok
    levels = response.parsed_body.css('h1, h2, h3, h4, h5, h6').map { |heading| heading.name[1].to_i }

    assert_equal 1, levels.first, "#{path} should start with h1"
    levels.each_cons(2) do |previous, current|
      assert_operator current, :<=, previous + 1, "#{path}: h#{previous} is followed by h#{current}"
    end
  end
end
