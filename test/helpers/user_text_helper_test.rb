require 'test_helper'
require 'timeout'

class UserTextHelperTest < ActionView::TestCase
  test 'format_user_text html whitespace is formatted' do
    text = "line\nbreaks\nhere"
    assert_equal '<p>line<br>breaks<br>here</p>', format_user_text(text, 'html')
  end

  test 'format_user_text html just whitespace' do
    text = "\n\n"
    assert_equal '<p><br><br></p>', format_user_text(text, 'html')
  end

  test 'format_user_text html links are linkified' do
    text = 'my url is https://example.com yes'
    assert_equal '<p>my url is <a href="https://example.com" rel="nofollow">https://example.com</a> yes</p>', format_user_text(text, 'html')
  end

  test 'format_user_text html links are linkified but without punctuation' do
    text = 'my url is https://example.com.'
    assert_equal '<p>my url is <a href="https://example.com" rel="nofollow">https://example.com</a>.</p>', format_user_text(text, 'html')
  end

  test 'format_user_text html links are linkified with trailing slashes' do
    text = 'my url is https://example.com/.'
    assert_equal '<p>my url is <a href="https://example.com/" rel="nofollow">https://example.com/</a>.</p>', format_user_text(text, 'html')
  end

  test 'format_user_text html links are linkified with dashes' do
    text = 'my url is https://example.com/some-path.'
    assert_equal '<p>my url is <a href="https://example.com/some-path" rel="nofollow">https://example.com/some-path</a>.</p>', format_user_text(text, 'html')
  end

  test 'format_user_text html links are linkified when repeated (partially)' do
    text = 'my url is https://example.com/ and https://example.com/some-path.'
    assert_equal '<p>my url is <a href="https://example.com/" rel="nofollow">https://example.com/</a> and <a href="https://example.com/some-path" rel="nofollow">https://example.com/some-path</a>.</p>', format_user_text(text, 'html')
  end

  test 'format_user_text just https:// is not linkified' do
    text = 'my url is https://'
    assert_equal '<p>my url is https://</p>', format_user_text(text, 'html')
  end

  test 'format_user_text html no hang on long text' do
    assert_no_error_reported do
      text = Rails.root.join('test/fixtures/files/hamlet.txt').read
      Timeout.timeout(1) do
        format_user_text(text, 'html')
      end
    end
  end

  test 'format_user_text no hang on urls inside style, script, or removed nodes' do
    texts = ['<style> https://example.com</style>', "<script>a\nhttps://example.com</script>", '<svg><style> https://example.com</style></svg>', '<svg><script><desc><iframe src="https://www.youtube.com/embed/x">(https://example.com)']
    %w[html markdown].product(texts).each do |markup, text|
      Timeout.timeout(2) do
        assert_equal '', format_user_text(text, markup).gsub(%r{</?p>|\n}, ''), "#{markup}: #{text}"
      end
    end
  end

  test 'format_user_text markdown paragraphs' do
    text = "p1\n\np2"
    assert_equal("<p>p1</p>\n<p>p2</p>\n", format_user_text(text, 'markdown'))
  end

  test 'format_user_text markdown single line uses a paragraph' do
    text = 'p1'
    assert_equal("<p>p1</p>\n", format_user_text(text, 'markdown'))
  end

  test 'format_user_text adds syntax highlighting to code blocks' do
    rendered = format_user_text("```js\nconst answer = 42;\n```", 'markdown')

    assert_includes rendered, '<pre class="prettyprint"><code>const answer = 42;'
  end

  test 'format_user_text adds syntax highlighting to HTML preformatted blocks' do
    rendered = format_user_text('<pre><code>const answer = 42;</code></pre>', 'html')

    assert_includes rendered, '<pre class="prettyprint"><code>const answer = 42;</code></pre>'
  end

  test 'format_user_text html paragraphs' do
    text = "p1\n\np2"
    assert_equal('<p>p1<br><br>p2</p>', format_user_text(text, 'html'))
  end

  test 'format_user_text html paragraphs with block inside' do
    text = "p1\n<ul><li>ul</li></ul>\np2"
    assert_equal('<p>p1</p><ul><li>ul</li></ul><p>p2</p>', format_user_text(text, 'html'))
  end

  test 'format_user_text html single line uses a paragraph' do
    text = 'p1'
    assert_equal('<p>p1</p>', format_user_text(text, 'html'))
  end

  test 'format_user_text_as_plain html entities' do
    text = 'A&W'
    user_text = format_user_text_as_plain(text, 'html')
    assert_equal('A&amp;W', user_text)
    assert user_text.html_safe?
  end

  test 'detect_possible_user_references simple' do
    user_references = detect_possible_mentions(<<~TEXT, 'markdown')
      @user1 @user2 @user1 @"user 3" @"too long to be a real user name too long to be a real user name"
    TEXT
    assert_equal ['@user1', '@user2', '@"user 3"'], user_references.to_a
  end

  test 'detect_possible_user_references start of line' do
    user_references = detect_possible_mentions('@user1 is cool', 'markdown')
    assert_equal ['@user1'], user_references.to_a
  end

  test 'detect_possible_user_references end of line' do
    user_references = detect_possible_mentions("you know who's cool? @user1", 'markdown')
    assert_equal ['@user1'], user_references.to_a
  end

  test 'detect_possible_user_references containing punctuation' do
    user_references = detect_possible_mentions("hey @user.1 - what's up?", 'markdown')
    assert_equal ['@user.1'], user_references.to_a
  end

  test 'detect_possible_user_references quoted user' do
    user_references = detect_possible_mentions('hey @"user1" - what is up?', 'markdown')
    assert_equal ['@"user1"'], user_references.to_a
  end

  test 'detect_possible_user_references quoted user with spaces' do
    user_references = detect_possible_mentions('hey @"user 1" - what is up?', 'markdown')
    assert_equal ['@"user 1"'], user_references.to_a
  end

  test 'detect_possible_user_references inside <code>' do
    user_references = detect_possible_mentions('<code>@user1</code>', 'html')
    assert_empty user_references.to_a
  end

  test 'rendering multiple mentions' do
    comment = Comment.new(text: 'There are 3 users involved here - you, @Geoffrey, and @"Timmy O\'Toole".', text_markup: 'markdown')
    comment.construct_mentions(detect_possible_mentions(comment.text, comment.text_markup))
    rendered = format_user_text(comment.text, comment.text_markup, mentions: comment.mentions)
    expected = <<~HTML
      <p>There are 3 users involved here - you, <a href="/en/users/#{users(:geoff).id}-geoffrey">@Geoffrey</a>, and <a href="/en/users/#{users(:one).id}-timmy-o-toole">@Timmy O'Toole</a>.</p>
    HTML
    assert_equal expected, rendered
  end

  test 'format_user_text markdown no emphasis in urls with underscores' do
    text = 'https://example.com/its_my_url'
    assert_equal("<p><a href=\"https://example.com/its_my_url\" rel=\"nofollow\">https://example.com/its_my_url</a></p>\n", format_user_text(text, 'markdown'))
  end

  test 'commonmarker preserves existing extensions without enabling task lists or autolinks' do
    text = "- [x] done\n- [ ] todo\n\nwww.example.com\n\n~~deleted~~"
    rendered = format_user_text(text, 'markdown', markdown_renderer: :commonmarker)
    assert_includes rendered, '<li>[x] done</li>'
    assert_includes rendered, '<li>[ ] todo</li>'
    assert_includes rendered, '<p>www.example.com</p>'
    assert_includes rendered, '<del>deleted</del>'
    assert_not_includes rendered, '<input'
  end

  test 'commonmarker output uses the existing sanitizer and link policy' do
    text = '<b>safe</b> <script>alert(1)</script> [link](https://example.com)'
    rendered = format_user_text(text, 'markdown', markdown_renderer: :commonmarker)
    assert_includes rendered, '<b>safe</b>'
    assert_not_includes rendered, '<script'
    assert_not_includes rendered, 'alert(1)'
    assert_includes rendered, '<a href="https://example.com" rel="nofollow">link</a>'
  end

  test 'markdown table alignment survives sanitization with both renderers' do
    text = "| Left | Center | Right |\n| :--- | :---: | ---: |\n| a | b | c |"
    cases = {
      redcarpet: ['style', ['text-align: left', 'text-align: center', 'text-align: right']],
      commonmarker: ['align', %w[left center right]],
    }
    cases.each do |renderer, (attribute, expected)|
      fragment = Nokogiri::HTML.fragment(format_user_text(text, 'markdown', markdown_renderer: renderer))
      assert_equal expected * 2, fragment.css('th, td').map { |cell| cell[attribute] }, renderer.to_s
    end
  end

  test 'commonmarker ordered lists retain their starting number' do
    fragment = Nokogiri::HTML.fragment(format_user_text("3. three\n4. four", 'markdown', markdown_renderer: :commonmarker))
    assert_equal '3', fragment.at_css('ol')['start']
    assert_equal %w[three four], fragment.css('ol > li').map(&:text)
  end

  test 'html preserves list and table formatting while removing unsafe attributes' do
    text = '<ol start="3" onclick="alert(1)"><li>three</li></ol><table><tr><th align="center">heading</th><td style="text-align: right" onclick="alert(1)">cell</td></tr></table>'
    fragment = Nokogiri::HTML.fragment(format_user_text(text, 'html'))
    assert_equal '3', fragment.at_css('ol')['start']
    assert_equal 'center', fragment.at_css('th')['align']
    assert_equal 'text-align: right', fragment.at_css('td')['style']
    assert_empty fragment.css('[onclick]')
  end

  test 'commonmarker renders emphasis around CJK punctuation' do
    text = "中文**「粗体」**中文\n\n日本語*「強調」*です"
    expected = "<p>中文<strong>「粗体」</strong>中文</p>\n<p>日本語<em>「強調」</em>です</p>\n"
    assert_equal expected, format_user_text(text, 'markdown', markdown_renderer: :commonmarker)
  end

  test 'commonmarker supports unambiguous no-space headings' do
    text = "#heading#\n\n##another heading\n"
    rendered = format_user_text(text, 'markdown', markdown_renderer: :commonmarker)
    assert_includes rendered, '<h1>heading</h1>'
    assert_includes rendered, '<h2>another heading</h2>'
  end

  test 'commonmarker supports unambiguous no-space headings in blockquotes' do
    ['> #heading', '>#heading#', ' > > ##heading##', "before\n\n> #heading\r\n"].each do |text|
      redcarpet = Nokogiri::HTML.fragment(format_user_text(text, 'markdown', markdown_renderer: :redcarpet))
      commonmarker = Nokogiri::HTML.fragment(format_user_text(text, 'markdown', markdown_renderer: :commonmarker))
      assert_equal redcarpet.css('blockquote h1, blockquote h2').map(&:to_html), commonmarker.css('blockquote h1, blockquote h2').map(&:to_html), text
      assert_equal 1, commonmarker.css('blockquote h1, blockquote h2').length, text
    end
  end

  test 'commonmarker does not rewrite ambiguous quoted headings' do
    ['>  #heading', '    > #heading', "> - item\n> #heading", "- item\n> #heading", "> ```\n> #heading\n> ```", "<div>\n\n> #heading\n\n</div>"].each do |text|
      redcarpet = Nokogiri::HTML.fragment(format_user_text(text, 'markdown', markdown_renderer: :redcarpet))
      commonmarker = Nokogiri::HTML.fragment(format_user_text(text, 'markdown', markdown_renderer: :commonmarker))
      assert_empty redcarpet.css('h1'), text
      assert_empty commonmarker.css('h1'), text
    end
  end

  test 'commonmarker does not rewrite possible headings in code, HTML, or list continuations' do
    ["```\n#heading\n```", "~~~\n#heading\n~~~"].each do |text|
      assert_equal "<pre class=\"prettyprint\"><code>#heading\n</code></pre>\n", format_user_text(text, 'markdown', markdown_renderer: :commonmarker)
    end
    assert_includes format_user_text("<div>\n\n#heading\n\n</div>", 'markdown', markdown_renderer: :commonmarker), '<p>#heading</p>'
    assert_includes format_user_text("- item\n#heading", 'markdown', markdown_renderer: :commonmarker), "<li>item\n#heading</li>"
  end

  test 'mailer views use Commonmarker as the default Markdown renderer' do
    assert_equal "<p><del>old</del></p>\n", ForumMailer.new.view_context.format_user_text('~old~', 'markdown')
  end

  def request_locale
    locales(:english)
  end
end
