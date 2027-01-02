require 'test_helper'

class ScriptsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'code search rejects multiline queries' do
    sign_in users(:one)
    ScriptCodeSearch.expects(:search).never

    ["first\nsecond", "first\rsecond", "first\r\nsecond", "\n"].each do |query|
      get code_search_scripts_url(locale: :en), params: { c: query }
      assert_response :unprocessable_content
      assert_equal 'Code search query must be a single line', response.body
    end
  end

  test 'code search accepts a single-line dash-prefixed query' do
    sign_in users(:one)
    ScriptCodeSearch.expects(:search).with('--example', limit_to_ids: nil).returns([])

    get code_search_scripts_url(locale: :en, format: :json, host: 'api.greasyfork.local'), params: { c: '--example', meta: '1' }
    assert_response :ok
    assert_equal({ 'count' => 0 }, response.parsed_body)
  end

  test 'code search redirects blank queries' do
    sign_in users(:one)
    ScriptCodeSearch.expects(:search).never

    [nil, '', ' '].each do |query|
      get code_search_scripts_url(locale: :en), params: { c: query }
      assert_response :moved_permanently
    end
  end

  test 'code search rejects fewer than three characters for both backends' do
    sign_in users(:mod)
    ScriptCodeSearch.expects(:search).never
    ElasticsearchCodeSearch.expects(:search).never

    backends = [nil, '1']
    %w[a ab é字].each do |query|
      backends.each do |backend|
        get code_search_scripts_url(locale: :en), params: { c: query, elasticsearch: backend }
        assert_response :unprocessable_content
        assert_equal 'Code search requires at least 3 characters.', response.body
      end
    end
  end

  test 'code search accepts three characters' do
    sign_in users(:one)
    ScriptCodeSearch.expects(:search).with('é字a', limit_to_ids: nil).returns([])
    get code_search_scripts_url(locale: :en, format: :json, host: 'api.greasyfork.local'), params: { c: 'é字a' }
    assert_response :ok
  end

  test 'code search reports elasticsearch timeouts in html' do
    sign_in users(:mod)
    error = ElasticsearchCodeSearch::SearchTimeoutError.new('timed out')
    ElasticsearchCodeSearch.stubs(:search).raises(error)
    Sentry.expects(:capture_exception).with(error)

    get code_search_scripts_url(locale: :en), params: { c: 'test', elasticsearch: '1' }
    assert_response :gateway_timeout
    assert_equal 'Code search timed out. Please try a more specific search or try again later.', response.body
  end

  test 'code search reports elasticsearch timeouts in api responses' do
    sign_in users(:mod)
    error = ElasticsearchCodeSearch::SearchTimeoutError.new('timed out')
    ElasticsearchCodeSearch.stubs(:search).raises(error)
    Sentry.expects(:capture_exception).with(error).twice

    get code_search_scripts_url(locale: :en, format: :json, host: 'api.greasyfork.local'), params: { c: 'test', elasticsearch: '1' }
    assert_response :gateway_timeout
    assert_equal({ 'error' => 'Code search timed out. Please try a more specific search or try again later.' }, response.parsed_body)

    get code_search_scripts_url(locale: :en, format: :jsonp, host: 'api.greasyfork.local'), params: { c: 'test', elasticsearch: '1', callback: 'callback' }
    assert_response :gateway_timeout
    assert_includes response.body, 'callback('
    assert_includes response.body, 'Code search timed out.'
  end

  test 'only moderators can enable elasticsearch code search' do
    sign_in users(:one)
    ScriptCodeSearch.expects(:search).with('test', limit_to_ids: nil).returns([])
    ElasticsearchCodeSearch.expects(:search).never
    get code_search_scripts_url(locale: :en, format: :json, host: 'api.greasyfork.local'), params: { c: 'test', elasticsearch: '1' }
    assert_response :ok
  end

  test 'moderators can enable elasticsearch code search' do
    sign_in users(:mod)
    ScriptCodeSearch.expects(:search).never
    ElasticsearchCodeSearch.expects(:search).with('test', limit_to_ids: nil).returns([])
    get code_search_scripts_url(locale: :en, format: :json, host: 'api.greasyfork.local'), params: { c: 'test', elasticsearch: '1' }
    assert_response :ok
  end

  test 'code search options retain experimental and deleted filters' do
    sign_in users(:mod)
    ElasticsearchCodeSearch.expects(:search).with('test', limit_to_ids: nil).returns([])
    get code_search_scripts_url(locale: :en), params: { c: 'test', elasticsearch: '1', include_deleted: '1' }
    assert_response :ok
    assert_select '#script-list-sort a[href*="elasticsearch=1"][href*="include_deleted=1"]'
    assert_select '#script-language-filter a[href*="elasticsearch=1"][href*="include_deleted=1"]'
  end

  test 'only moderators see the experimental code search option' do
    sign_in users(:one)
    get search_url(locale: :en)
    assert_response :ok
    assert_select '#code-search-elasticsearch', count: 0
    assert_select '#code-search input[name=c][minlength="3"]', count: 1

    sign_out users(:one)
    sign_in users(:mod)
    get search_url(locale: :en)
    assert_response :ok
    assert_select '#code-search-elasticsearch[name=elasticsearch][value="1"]', count: 1
  end

  test 'script page has a meta description' do
    script = scripts(:one)

    get script_path(script, locale: :en)

    assert_response :ok
    assert_equal script.description, response.parsed_body.at_css('meta[name="description"]')['content']
  end

  test 'accepted defunct domain is plain text on script page and remains directly navigable' do
    script = scripts(:example_com_application)
    DefunctSite.create!(domain: 'example.com', status: :accepted, reviewed_at: Time.current)
    stub_es(Script)
    Script.any_instance.stubs(:similar_scripts).returns([])

    get script_path(script, locale: :en)

    assert_response :ok
    assert_select '.script-show-applies-to a[href=?]', by_site_scripts_path(site: 'example.com', locale: :en), count: 0
    assert_select '.script-show-applies-to', text: /example\.com/

    get by_site_scripts_path(site: 'example.com', locale: :en)

    assert_response :ok
    assert_select 'a.script-link[href=?]', script_path(script, locale: :en)
  end

  test 'script info and code pages link to AI explanations for the displayed version' do
    script = scripts(:one)
    script_version = script.newest_saved_script_version
    source_url = script.code_url(version_id: script_version.id, force_production: true, short: true)
    assert_equal 'update.greasyfork.org', URI.parse(source_url).host
    assert_equal "/scripts/#{script.id}/#{script_version.id}.user.js", URI.parse(source_url).path
    html_code_url = "https://greasyfork.org/scripts/#{script.id}/code"
    show_url = "https://greasyfork.org/scripts/#{script.id}"
    [source_url, html_code_url, show_url].each do |url|
      assert_equal 443, URI.parse(url).port
      assert_not_includes url, ':3000'
      assert_not_includes url, 'version='
    end

    [script_path(script, locale: :en), show_code_script_path(script, locale: :en)].each do |path|
      get path

      assert_response :ok
      links = response.parsed_body.css('a.ai-explanation-link')
      assert_equal ['✨ Explain code.'], links.map(&:text)
      assert_select '#script-feedback-suggestion a.ai-explanation-link'
      assert_equal '✨ Explain code.', response.parsed_body.at_css('#script-feedback-suggestion a').text
      assert_select '#ai-explanation-warning'
      assert_select '#ai-explanation-warning-title', text: 'Before using AI'
      assert_select '#ai-explanation-warning', text: /AI-generated explanations may be inaccurate or incomplete/
      assert_select '#ai-explanation-warning', text: /A Claude account is required/
      assert_select 'a.ai-explanation-continue[target="_blank"][rel="noopener noreferrer"]'
      assert_select 'button.ai-explanation-continue', count: 0
      links.each do |link|
        prompt = URI.decode_www_form(URI.parse(link['href']).query).to_h.fetch('q')
        assert_includes prompt, source_url
        assert_includes prompt, html_code_url
        assert_includes prompt, show_url
        assert_includes prompt, 'supplementary context'
        assert_includes prompt, 'may be inaccurate or incomplete'
        assert_includes prompt, 'Explain the functionality of this script'
        assert_includes prompt, 'Respond in English'
      end
    end
  end

  test 'script AI explanation prompt requests the page language' do
    script = scripts(:one)
    get script_path(script, locale: :fr)

    prompt = response.parsed_body.at_css('a.ai-explanation-link')['href']
    prompt = URI.decode_www_form(URI.parse(prompt).query).to_h.fetch('q')
    assert_includes prompt, 'Respond in French'
  end

  test 'render scripts as json' do
    stub_es(Script)
    get scripts_url(locale: :en, format: :json, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render script as json' do
    get script_url(Script.first, locale: :en, format: :json, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render script stats as json' do
    get stats_script_url(Script.first, locale: :en, format: :json, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render script stats as csv' do
    get stats_script_url(Script.first, locale: :en, format: :csv, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render library stats as json' do
    get stats_script_url(scripts(:library), locale: :en, format: :json, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test 'render library stats as csv' do
    get stats_script_url(scripts(:library), locale: :en, format: :csv, host: 'api.greasyfork.local')
    assert_response :ok
  end

  test '410 for code on script deleted' do
    script = Script.first
    script.destroy!

    get user_js_script_url(script, name: script.url_name, locale: :en)
    assert_response :gone
  end

  test '404 for code on script does not exist yet' do
    id = Script.last.id + 1000
    get user_js_script_url(id, name: 'whatever', locale: :en)
    assert_response :not_found
  end
end
