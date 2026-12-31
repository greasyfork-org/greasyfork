require 'test_helper'
require 'js_executor'

class JsExecutorTest < ActiveSupport::TestCase
  test 'extract URLS' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls("window.location.assign('http://example.com')").to_a
  end

  test 'window properties are available as globals' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls(<<~JS).to_a
      window.customDestination = { url: 'http://example.com' };
      if (window.document !== document || window.location !== location) throw new Error();
      location.assign(customDestination.url);
    JS
  end

  test 'global assignments update window properties' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls(<<~JS).to_a
      window.customDestination = 'initial';
      customDestination = 'http://example.com';
      window.location.assign(window.customDestination);
    JS
  end

  test 'extract URLS via top-level location' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls("location.assign('http://example.com')").to_a
  end

  test 'extract URLs after top-level await' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls(<<~JS).to_a
      await Promise.resolve();
      location.assign('http://example.com');
    JS
  end

  test 'extract URLS via top-level location assignment' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls("location = 'http://example.com'").to_a
  end

  test 'extract URLs via document location' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls("document.location = 'http://example.com'").to_a
    assert_equal ['http://example.com'], JsExecutor.extract_urls("document.location.assign('http://example.com')").to_a
  end

  test 'extract URL objects passed to navigation functions' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls("location.assign(new URL('http://example.com'))").to_a
    assert_equal ['http://example.com'], JsExecutor.extract_urls("window.location = new URL('http://example.com')").to_a
  end

  test 'extract URLs opened with GM_openInTab' do
    %w[GM_openInTab window.GM_openInTab].each do |function|
      assert_equal ['http://example.com'], JsExecutor.extract_urls("#{function}('http://example.com')").to_a, function
    end
  end

  test 'extract URLs from timer callbacks' do
    %w[setTimeout setInterval window.setTimeout window.setInterval].each do |timer|
      assert_equal ['http://example.com'], JsExecutor.extract_urls("#{timer}(() => location.assign('http://example.com'), 0)").to_a, timer
    end
  end

  test 'extract URLs from event listener callbacks' do
    %w[addEventListener window.addEventListener document.addEventListener].each do |listener|
      assert_equal ['http://example.com'], JsExecutor.extract_urls("#{listener}('load', event => { if (event) location.assign('http://example.com'); })").to_a, listener
    end
  end

  test 'extract URLs from immediately executed on functions' do
    [
      "window.onload = function() { location.assign('http://example.com'); }",
      "document.onclick = function(event) { location.assign('http://example.com'); }",
      "document.body.onmouseover = function(event) { location.assign('http://example.com'); }",
      "onbeforeunload = function(event) { location.assign('http://example.com'); }",
    ].each do |code|
      assert_equal ['http://example.com'], JsExecutor.extract_urls(code).to_a, code
    end
  end

  test 'browser API placeholders allow scripts to continue' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls(<<~JS).to_a
      new MutationObserver(() => {}).observe(document.body);
      new window.XMLHttpRequest().open('GET', '/');
      new URL('http://example.com').searchParams.get('q');
      new URLSearchParams('q=test').get('q');
      new DOMParser().parseFromString('<p>test</p>', 'text/html').querySelector('p');
      CSS.supports('display', 'grid');
      visualViewport.width;
      location.assign('http://example.com');
    JS
  end

  test 'extract via set' do
    assert_equal ['http://example.com'], JsExecutor.extract_urls("window.location = 'http://example.com'").to_a
  end

  test 'ignoring non-strings where URLs should be' do
    assert_empty JsExecutor.extract_urls('window.location.assign(function() {})').to_a
  end

  test 'extract urls does not die on circular references on function call' do
    assert_empty JsExecutor.extract_urls(<<~JS).to_a
      a = {}
      a.foo = a
      window.location.assign(a)
    JS
  end

  test 'extract urls does not die on circular references on set' do
    assert_empty JsExecutor.extract_urls(<<~JS).to_a
      a = {}
      a.foo = a
      window.location = a
    JS
  end
end
