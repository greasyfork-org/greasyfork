require 'test_helper'

class HeadingOrderTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'the most visited pages do not skip heading levels' do
    stub_es(Script)
    script = scripts(:one)
    [
      script_path(script, locale: :en),
      show_code_script_path(script, locale: :en),
      feedback_script_path(script, locale: :en),
      script_script_versions_path(script, locale: :en),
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
      help_rules_path(locale: :en),
      help_user_js_conversions_path(locale: :en),
    ].each do |path|
      assert_heading_order(path)
    end
  end

  test 'a script set listing does not skip heading levels' do
    stub_es(Script)
    user = users(:one)
    set = ScriptSet.create!(user:, name: 'Test set', description: 'Scripts for testing')
    sign_in user
    assert_heading_order(scripts_path(set: set.id, locale: :en))
  end

  test 'the sign-in settings and 2FA setup pages do not skip heading levels' do
    sign_in users(:one)
    assert_heading_order(user_edit_sign_in_path(locale: :en))

    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    patch user_enable_2fa_path(locale: :en), params: { authenticity_token: token }
    assert_response :ok
    assert_no_skipped_heading_levels('2FA setup page')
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
    assert_no_skipped_heading_levels(path)
  end

  def assert_no_skipped_heading_levels(page_name)
    # The install dialogs are closed, so their headings aren't part of what the page shows.
    headings = response.parsed_body.css('h1, h2, h3, h4, h5, h6').reject { |heading| heading.ancestors('dialog').any? }
    levels = headings.map { |heading| heading.name[1].to_i }

    assert_equal 1, levels.first, "#{page_name} should start with h1"
    levels.each_cons(2) do |previous, current|
      assert_operator current, :<=, previous + 1, "#{page_name}: h#{previous} is followed by h#{current}"
    end
  end
end
