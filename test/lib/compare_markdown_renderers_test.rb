require 'test_helper'

class CompareMarkdownRenderersTest < ActiveSupport::TestCase
  setup do
    comments = stub(pluck: [[6, "Text.\n\n<video src=\"https://example.com/v.mp4\">"], [5, "> hello \n"], [4, "```js\ntext"], [3, '~first~'], [2, 'unchanged']])
    profiles = stub(pluck: [[7, '~second~'], [6, '~third~']])
    attributes = stub(pluck: [[10, '~fourth~', nil]])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))
    User.stubs(:where).returns(stub(where: stub(not: stub(order: stub(limit: profiles)))))
    LocalizedScriptAttribute.stubs(:where).returns(stub(order: stub(limit: attributes)))
  end

  test 'diff limit applies across sources while preserving summaries' do
    output = run_comparison('DIFF_LIMIT' => '2')
    assert_equal ['comments 3', 'profiles 7'], diff_headers(output)
    assert_includes output, 'comments: 5 sampled, 1 exact matches, 4 matches after HTML/whitespace normalization'
    assert_includes output, 'profiles: 2 sampled'
    assert_includes output, 'script attributes: 1 sampled'
    assert_includes output, 'Total: 8 records'
  end

  test 'zero limit suppresses diffs and show diffs still prints all' do
    assert_empty diff_headers(run_comparison('DIFF_LIMIT' => '0'))
    assert_equal ['comments 3', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(run_comparison('SHOW_DIFFS' => '1'))
    assert_equal ['comments 3'], diff_headers(run_comparison('SHOW_DIFFS' => '1', 'DIFF_LIMIT' => '1'))
  end

  test 'negative diff limit is rejected' do
    error = assert_raises(RuntimeError) { run_comparison('DIFF_LIMIT' => '-1') }
    assert_equal 'DIFF_LIMIT must not be negative', error.message
  end

  test 'accepted emphasis differences are counted separately from matches and unresolved differences' do
    comments = stub(pluck: [
                      [9, 'Before **some words **, after'],
                      [8, '**first words ** and **second words **'],
                      [7, 'Before **some words **, plus ~other~'],
                      [6, '**ordinary bold**'],
                    ])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 4 sampled, 1 exact matches, 1 matches after HTML/whitespace normalization'
    assert_includes output, '  2 accepted differences, 1 unresolved differences'
    assert_equal ['comments 7', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_includes output, 'comments 7 (- Redcarpet, + Commonmarker): unresolved'
    assert_includes output, '  1 matches, 2 accepted differences, 4 unresolved differences'
    assert_equal ['comments 7'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
    assert_equal ['comments 7'], diff_headers(run_comparison('SHOW_DIFFS' => '1', 'DIFF_LIMIT' => '1'))
  end

  test 'accepted emphasis does not hide other markup differences' do
    run_comparison({})

    assert_nil accepted_difference_reason('<p>*<em title="emphasis">words *</em></p>', '<p>**words **</p>')
    assert_nil accepted_difference_reason('<p>*<em>words*</em></p>', '<p>**words**</p>')
    assert_nil accepted_difference_reason('<p>*<em>words *</em></p><p>one</p>', '<p>**words **</p><p>two</p>')
    assert_nil accepted_difference_reason('<p>*<em>words *</em></p><p>one two</p>', '<p>**words **</p><p>onetwo</p>')
  end

  test 'reviewed snapshots accept only the recorded source and outputs' do
    text = "paragraph\n#heading"
    comments = stub(pluck: [[662_338, text], [662_337, text], [662_338, "#{text}\n\n~other~"]])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))
    run_comparison({})
    helper = ApplicationController.helpers
    red = normalize_rendered_html(helper.format_user_text(text, 'markdown', markdown_renderer: :redcarpet))
    common = normalize_rendered_html(helper.format_user_text(text, 'markdown', markdown_renderer: :commonmarker))
    Digest::SHA256.stubs(:hexdigest).with(red).returns('afd170e1c59dded81c1c9fa4a79f277a8570b6db9a2ef51872b02f63ff6a931b')
    Digest::SHA256.stubs(:hexdigest).with(common).returns('8a42b2b3ab92741b438f3b6644b367dbf91e9a779b7073d47c184a024007c30c')
    Digest::SHA256.stubs(:hexdigest).with { |value| value != red && value != common }.returns('different')

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, '  1 accepted differences, 2 unresolved differences'
    assert_equal ['comments 662337', 'comments 662338', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 662337'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'manually numbered lists are accepted without hiding other differences' do
    comments = stub(pluck: [
                      [10, "1) **some words **\n\n2) second"],
                      [9, "Before\n\n1) **first**\n\n2) second\n\n3) third\n\nAfter"],
                      [8, "1) first\n2) second"],
                      [7, "1) first\n\n3) third"],
                      [6, "1) first\n\n2) second\n\n~other~"],
                      [5, "1. existing\n2. list\n\n1) first\n\n2) second"],
                    ])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 6 sampled, 0 exact matches, 0 matches after HTML/whitespace normalization'
    assert_includes output, '  4 accepted differences, 2 unresolved differences'
    assert_equal ['comments 7', 'comments 6', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 7'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'manually numbered lists followed by standalone images are accepted' do
    text = "1) first\n\n2) second\n\n<img src=\"https://example.com/image.png\">\n\nAfter"
    comments = stub(pluck: [[9, text], [8, "#{text}\n\n~other~"]])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, '  1 accepted differences, 1 unresolved differences'
    assert_equal ['comments 8', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 8'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'under-indented nested lists are accepted without hiding other differences' do
    text = "1. first\n2. second\n - child one\n - child two\n\nafter"
    comments = stub(pluck: [
                      [9, text],
                      [8, text.gsub("\n -", "\n  -")],
                      [7, "#{text}\n\n~other~"],
                      [6, text.gsub("\n -", "\n-")],
                      [5, text.gsub("\n -", "\n   -")],
                      [4, "**some words **\n\n#{text}"],
                    ])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 6 sampled, 0 exact matches, 1 matches after HTML/whitespace normalization'
    assert_includes output, '  3 accepted differences, 2 unresolved differences'
    assert_equal ['comments 7', 'comments 6', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 7'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'nested list acceptance preserves item content and placement' do
    run_comparison({})

    nested = '<ol><li>one</li><li>two<ul><li>child</li></ul></li></ol>'
    assert_nil accepted_difference_reason(nested, '<ol><li>one</li><li>two</li></ol><ul><li>changed</li></ul>')
    assert_nil accepted_difference_reason(nested, '<ol><li>changed</li><li>two</li></ol><ul><li>child</li></ul>')
    assert_nil accepted_difference_reason(nested, '<ol><li>one</li><li>two</li></ol><p>other</p><ul><li>child</li></ul>')
  end

  test 'blank lines between blockquotes are accepted without hiding other differences' do
    text = "> > inner\n\n> link\n\n> text\n\nafter"
    comments = stub(pluck: [
                      [9, text],
                      [8, "> one\n\n> two\n\nafter"],
                      [7, "#{text}\n\n~other~"],
                      [6, "> one\n>\n> two\n\nafter"],
                      [5, "**some words **\n\n#{text}"],
                      [4, "> 1. first\n> 2. second\n>  - child\n\n> after"],
                    ])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 6 sampled, 0 exact matches, 1 matches after HTML/whitespace normalization'
    assert_includes output, '  4 accepted differences, 1 unresolved differences'
    assert_equal ['comments 7', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 7'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'blockquote acceptance preserves content, attributes, and intervening elements' do
    run_comparison({})

    joined = '<blockquote><p>one</p><p>two</p></blockquote>'
    nested_joined = '<blockquote><blockquote><p>one</p><p>two</p></blockquote><p>three</p></blockquote>'
    nested_split = '<blockquote><blockquote><p>one</p></blockquote><blockquote><p>two</p></blockquote></blockquote><blockquote><p>three</p></blockquote>'
    assert_equal 'separated blockquotes', accepted_difference_reason(nested_joined, nested_split)
    assert_nil accepted_difference_reason(joined, '<blockquote><p>one</p></blockquote><blockquote><p>changed</p></blockquote>')
    assert_nil accepted_difference_reason(joined, '<blockquote><p>one</p></blockquote><p>middle</p><blockquote><p>two</p></blockquote>')
    assert_nil accepted_difference_reason(joined, '<blockquote><p>one</p></blockquote><blockquote title="quote"><p>two</p></blockquote>')
    assert_nil accepted_difference_reason('<blockquote title="quote"><p>one</p><p>two</p></blockquote>', '<blockquote><p>one</p></blockquote><blockquote><p>two</p></blockquote>')
  end

  test 'fenced code in list items is accepted without hiding other differences' do
    list = "- item\n  ```js\n  const x = 1;\n  ```"
    comments = stub(pluck: [
                      [9, list],
                      [8, "- item\n  ```\n  code\n  ```"],
                      [7, "#{list}\n\n~other~"],
                      [6, "#{list}\n\n**some words **"],
                    ])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 4 sampled, 0 exact matches, 0 matches after HTML/whitespace normalization'
    assert_includes output, '  3 accepted differences, 1 unresolved differences'
    assert_equal ['comments 7', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 7'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'fenced code acceptance preserves code content and other contexts' do
    run_comparison({})

    assert_nil accepted_difference_reason("<ul><li><code>js\none\n</code></li></ul>", '<ul><li><pre><code>two</code></pre></li></ul>')
    assert_nil accepted_difference_reason("<p><code>js\none\n</code></p>", '<pre><code>one</code></pre>')
    assert_nil accepted_difference_reason("<ul><li><code title=\"sample\">js\none\n</code></li></ul>", '<ul><li><pre><code>one</code></pre></li></ul>')
  end

  test 'code indentation tab expansion is an accepted difference' do
    comments = stub(pluck: [
                      [9, "```js\n  \talpha\n  \t\tbeta\n```"],
                      [8, "```\n  \talpha\n```\n\n~other~"],
                      [7, "```\na\tb\n```"],
                      [6, "```\n  \talpha\n```\n\n**some words **"],
                    ])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, '  2 accepted differences, 2 unresolved differences'
    assert_equal ['comments 8', 'comments 7', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 8'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'tab indentation acceptance does not hide other code changes' do
    run_comparison({})

    assert_nil accepted_difference_reason('<pre><code>    alpha</code></pre>', "<pre><code>  \tbeta</code></pre>")
    assert_nil accepted_difference_reason('<pre><code>     alpha</code></pre>', "<pre><code>  \talpha</code></pre>")
    assert_nil accepted_difference_reason('<p><code>    alpha</code></p>', "<p><code>  \talpha</code></p>")
  end

  test 'normalization ignores only one final newline in preformatted blocks' do
    run_comparison({})

    plain = normalize_rendered_html('<pre><code>text</code></pre>')
    trailing = normalize_rendered_html("<pre><code>text\n</code></pre>")
    blank_line = normalize_rendered_html("<pre><code>text\n\n</code></pre>")

    assert_equal plain, trailing
    assert_not_equal trailing, blank_line
    assert_not_equal normalize_rendered_html('<code>text</code>'), normalize_rendered_html("<code>text\n</code>")
  end

  test 'normalization ignores trailing spaces and tabs in plain preformatted code' do
    run_comparison({})

    plain = "<pre><code>first\n\nlast</code></pre>"
    assert_equal normalize_rendered_html(plain), normalize_rendered_html("<pre><code>first\n \nlast</code></pre>")
    assert_equal normalize_rendered_html(plain), normalize_rendered_html("<pre><code>first \t\n \t \nlast\t</code></pre>")
    assert_not_equal normalize_rendered_html(plain), normalize_rendered_html("<pre><code>first\n\n\nlast</code></pre>")
    assert_not_equal normalize_rendered_html(plain), normalize_rendered_html("<pre><code>first\n last</code></pre>")
    assert_not_equal normalize_rendered_html('<pre><code>first second</code></pre>'), normalize_rendered_html("<pre><code>first\tsecond</code></pre>")
    assert_not_equal normalize_rendered_html("<pre><code title=\"styled\">first\n\nlast</code></pre>"), normalize_rendered_html("<pre><code title=\"styled\">first\n \nlast</code></pre>")
    assert_not_equal normalize_rendered_html("<code>first\n\nlast</code>"), normalize_rendered_html("<code>first\n \nlast</code>")
  end

  test 'trailing code whitespace does not conceal other renderer differences' do
    text = "```diff\n--- old\t\n+++ new\t\n```"
    comments = stub(pluck: [[9, text], [8, "#{text}\n\n~other~"]])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 2 sampled, 0 exact matches, 1 matches after HTML/whitespace normalization'
    assert_equal ['comments 8', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 8'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'normalization ignores edge spaces and tabs in standalone inline code paragraphs' do
    run_comparison({})

    plain = '<p><code>text</code></p>'
    assert_equal normalize_rendered_html(plain), normalize_rendered_html("<p><code>\t \ttext \t</code></p>")
    assert_not_equal normalize_rendered_html(plain), normalize_rendered_html('<p><code>other</code></p>')
    assert_not_equal normalize_rendered_html('<p>before<code>text</code></p>'), normalize_rendered_html("<p>before<code>\ttext</code></p>")
    assert_not_equal normalize_rendered_html('<p><code title="styled">text</code></p>'), normalize_rendered_html("<p><code title=\"styled\">\ttext</code></p>")
    assert_not_equal normalize_rendered_html('<p><code>text one</code></p>'), normalize_rendered_html('<p><code>text  one</code></p>')
  end

  test 'inline code edge whitespace does not conceal other renderer differences' do
    text = "`\tfirst`\n\n`\t\tsecond`"
    comments = stub(pluck: [[9, text], [8, "#{text}\n\n~other~"]])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 2 sampled, 0 exact matches, 1 matches after HTML/whitespace normalization'
    assert_equal ['comments 8', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 8'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'normalization ignores the nesting order of matching bold and italic content' do
    run_comparison({})

    bold_first = '<p><strong><em>text <code>example</code> more</em></strong></p>'
    italic_first = '<p><em><strong>text <code>example</code> more</strong></em></p>'
    assert_equal normalize_rendered_html(bold_first), normalize_rendered_html(italic_first)
    assert_equal normalize_rendered_html('<p><strong><em><strong><em>text</em></strong></em></strong></p>'),
                 normalize_rendered_html('<p><em><em><strong><strong>text</strong></strong></em></em></p>')
    assert_not_equal normalize_rendered_html('<p><strong><em>text</em> more</strong></p>'), normalize_rendered_html('<p><em><strong>text</strong></em> more</p>')
    assert_not_equal normalize_rendered_html('<p><strong title="bold"><em>text</em></strong></p>'), normalize_rendered_html('<p><em><strong title="bold">text</strong></em></p>')
    assert_not_equal normalize_rendered_html('<p><strong><em title="emphasis">text</em></strong></p>'), normalize_rendered_html('<p><em title="emphasis"><strong>text</strong></em></p>')
    assert_not_equal normalize_rendered_html('<code><strong><em>text</em></strong></code>'), normalize_rendered_html('<code><em><strong>text</strong></em></code>')
  end

  test 'bold italic order does not conceal other renderer differences' do
    comments = stub(pluck: [[9, '***bold italic***'], [8, '***bold italic*** and ~other~']])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 2 sampled, 0 exact matches, 1 matches after HTML/whitespace normalization'
    assert_equal ['comments 8', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 8'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'normalization ignores spacing around markup while preserving content and code' do
    run_comparison({})

    assert_equal normalize_rendered_html('<blockquote><p>text</p></blockquote>'), normalize_rendered_html('<blockquote><p>text </p></blockquote>')
    assert_equal normalize_rendered_html('<p><em>text</em></p>'), normalize_rendered_html('<p><em>text </em></p>')
    assert_equal normalize_rendered_html('<ul><li>text</li></ul>'), normalize_rendered_html('<ul><li> text </li></ul>')
    assert_equal normalize_rendered_html('<h1><em>text</em></h1>'), normalize_rendered_html('<h1><em> text </em></h1>')
    assert_equal normalize_rendered_html('<table><tr><td>text</td></tr></table>'), normalize_rendered_html('<table><tr><td> text </td></tr></table>')
    assert_equal normalize_rendered_html('<div>text</div>'), normalize_rendered_html('<div> text </div>')
    assert_equal normalize_rendered_html('<p>text <em>more</em></p>'), normalize_rendered_html('<p>text<em>more</em></p>')
    assert_equal normalize_rendered_html('<ul><li><em>text</em> more</li></ul>'), normalize_rendered_html('<ul><li><em>text</em>more</li></ul>')
    assert_equal normalize_rendered_html('<p><em>one</em> <strong>two</strong></p>'), normalize_rendered_html('<p><em>one</em><strong>two</strong></p>')
    assert_not_equal normalize_rendered_html('<p>text more</p>'), normalize_rendered_html('<p>textmore</p>')
    assert_not_equal normalize_rendered_html('<p>text <em>more</em></p>'), normalize_rendered_html('<p>text <strong>more</strong></p>')
    assert_equal normalize_rendered_html('<p><code>text </code></p>'), normalize_rendered_html('<p><code>text</code></p>')
    assert_not_equal normalize_rendered_html('<h1><code> text</code></h1>'), normalize_rendered_html('<h1><code>text</code></h1>')
    assert_equal normalize_rendered_html('<pre><code>text </code></pre>'), normalize_rendered_html('<pre><code>text</code></pre>')
    assert_not_equal normalize_rendered_html('<p>&nbsp;text</p>'), normalize_rendered_html('<p>text</p>')
  end

  test 'normalization handles adjacent text around removed paragraphs and block elements' do
    run_comparison({})

    plain = '<blockquote><hr>below!<p></p><p>after</p></blockquote>'
    spaced = '<blockquote><hr> below! <p></p><p>after</p></blockquote>'
    assert_equal normalize_rendered_html(plain), normalize_rendered_html(spaced)
    assert_equal normalize_rendered_html('<blockquote><hr>below!<p>after</p></blockquote>'), normalize_rendered_html("<blockquote><hr>below! <p></p>\n<p>after</p></blockquote>")
    assert_equal normalize_rendered_html('<div>before after</div>'), normalize_rendered_html('<div>before <p></p> after</div>')
    assert_equal normalize_rendered_html('<div>text<ul><li>item</li></ul></div>'), normalize_rendered_html('<div>text <ul><li>item</li></ul></div>')
    assert_equal normalize_rendered_html('<p>text <br>after</p>'), normalize_rendered_html('<p>text<br>after</p>')
    assert_not_equal normalize_rendered_html('<pre>text <hr></pre>'), normalize_rendered_html('<pre>text<hr></pre>')
  end

  test 'normalization ignores a trailing line break after text in a list item' do
    run_comparison({})

    assert_equal normalize_rendered_html('<ul><li>text</li></ul><p>after</p>'), normalize_rendered_html('<ul><li>text<br></li></ul><p>after</p>')
    assert_not_equal normalize_rendered_html('<ul><li>text<br></li></ul>'), normalize_rendered_html('<ul><li>text<br><br></li></ul>')
    assert_not_equal normalize_rendered_html('<ul><li>text<br>more</li></ul>'), normalize_rendered_html('<ul><li>textmore</li></ul>')
    assert_not_equal normalize_rendered_html('<ul><li>text<br title="break"></li></ul>'), normalize_rendered_html('<ul><li>text</li></ul>')
    assert_not_equal normalize_rendered_html('<ul><li><br></li></ul>'), normalize_rendered_html('<ul><li></li></ul>')
  end

  test 'a trailing list item break does not conceal other renderer differences' do
    text = "- item  \n\nafter"
    comments = stub(pluck: [[9, text], [8, "#{text}\n\n~other~"]])
    Comment.stubs(:where).returns(stub(order: stub(limit: comments)))

    output = run_comparison('SHOW_DIFFS' => '1')
    assert_includes output, 'comments: 2 sampled, 0 exact matches, 1 matches after HTML/whitespace normalization'
    assert_equal ['comments 8', 'profiles 7', 'profiles 6', 'script attributes 10'], diff_headers(output)
    assert_equal ['comments 8'], diff_headers(run_comparison('DIFF_LIMIT' => '1'))
  end

  test 'normalization ignores only standalone video wrappers after a paragraph at the end' do
    run_comparison({})

    wrapped = '<p>text</p><p><video controls></video></p>'
    bare = "<p>text</p><video controls>\n</video>"
    assert_equal normalize_rendered_html(wrapped), normalize_rendered_html(bare)
    assert_not_equal normalize_rendered_html('<strong>text</strong><p><video controls></video></p>'), normalize_rendered_html('<strong>text</strong><video controls></video>')
    assert_not_equal normalize_rendered_html('<p>text</p><p><video controls></video></p><p>after</p>'), normalize_rendered_html('<p>text</p><video controls></video><p>after</p>')
    assert_not_equal normalize_rendered_html('<p>text</p><p title="video"><video controls></video></p>'), normalize_rendered_html('<p>text</p><video controls></video>')
    assert_not_equal normalize_rendered_html('<p>text</p><p><video controls>fallback</video></p>'), normalize_rendered_html('<p>text</p><video controls>fallback</video>')
  end

  test 'normalization ignores standalone image wrappers between a paragraph or list and a paragraph' do
    run_comparison({})

    %w[p ol].each do |previous|
      prefix = (previous == 'p') ? '<p>before</p>' : '<ol><li>before</li></ol>'
      assert_equal normalize_rendered_html("#{prefix}<p><img src=\"https://example.com/a.png\"></p><p>after</p>"),
                   normalize_rendered_html("#{prefix}<img src=\"https://example.com/a.png\"><p>after</p>")
    end
    assert_not_equal normalize_rendered_html('<strong>before</strong><p><img></p><p>after</p>'), normalize_rendered_html('<strong>before</strong><img><p>after</p>')
    assert_not_equal normalize_rendered_html('<p>before</p><p><img></p><strong>after</strong>'), normalize_rendered_html('<p>before</p><img><strong>after</strong>')
    assert_not_equal normalize_rendered_html('<p>before</p><p title="image"><img></p><p>after</p>'), normalize_rendered_html('<p>before</p><img><p>after</p>')
    assert_not_equal normalize_rendered_html('<p>before</p><p><img>text</p><p>after</p>'), normalize_rendered_html('<p>before</p><img>text<p>after</p>')
    assert_not_equal normalize_rendered_html('<p>before</p><p><img src="a"></p><p>after</p>'), normalize_rendered_html('<p>before</p><img src="b"><p>after</p>')
    assert_not_equal normalize_rendered_html('<p>before</p>text<p><img></p><p>after</p>'), normalize_rendered_html('<p>before</p>text<img><p>after</p>')
    assert_not_equal normalize_rendered_html('<p>before</p><p><img></p>text<p>after</p>'), normalize_rendered_html('<p>before</p><img>text<p>after</p>')
  end

  test 'normalization ignores a standalone break wrapper between the last two paragraphs' do
    run_comparison({})

    wrapped = '<p>before</p><p><br></p><p>after</p>'
    bare = '<p>before</p><br><p>after</p>'
    assert_equal normalize_rendered_html(wrapped), normalize_rendered_html(bare)
    assert_not_equal normalize_rendered_html('<p><br></p><p>after</p>'), normalize_rendered_html('<br><p>after</p>')
    assert_not_equal normalize_rendered_html("#{wrapped}<p>more</p>"), normalize_rendered_html("#{bare}<p>more</p>")
    assert_not_equal normalize_rendered_html('<p>before</p><p title="break"><br></p><p>after</p>'), normalize_rendered_html(bare)
    assert_not_equal normalize_rendered_html('<p>before</p><p><br><br></p><p>after</p>'), normalize_rendered_html(bare)
  end

  test 'normalization ignores empty paragraphs without hiding other content' do
    run_comparison({})

    plain = '<h3>heading</h3><details><summary>summary</summary><pre><code>text</code></pre></details>'
    spaced = "<p></p><h3>heading</h3><p> \n\t</p><details><p></p>\n<summary>summary</summary><pre><code>text</code></pre></details><p></p>"
    assert_equal normalize_rendered_html(plain), normalize_rendered_html(spaced)
    assert_equal normalize_rendered_html('<div><p>first</p><p>second</p></div>'), normalize_rendered_html('<div><p>first</p><p></p><p>second</p></div>')
    assert_not_equal normalize_rendered_html(plain), normalize_rendered_html('<h3>heading</h3><p title="empty"></p><details><summary>summary</summary><pre><code>text</code></pre></details>')
    assert_not_equal normalize_rendered_html('<div></div>'), normalize_rendered_html('<div><p><br></p></div>')
    assert_not_equal normalize_rendered_html('<div></div>'), normalize_rendered_html('<div><p>&nbsp;</p></div>')
    assert_not_equal normalize_rendered_html('<div></div>'), normalize_rendered_html('<div><p>text</p></div>')
    assert_not_equal normalize_rendered_html('<pre><code>text</code></pre>'), normalize_rendered_html('<pre><code>text<p></p></code></pre>')
  end

  private

  def run_comparison(overrides)
    keys = %w[LIMIT DIFF_LIMIT SHOW_DIFFS]
    original = ENV.to_h.slice(*keys)
    keys.each { |key| ENV.delete(key) }
    ENV.update(overrides)
    capture_io { load Rails.root.join('script/compare_markdown_renderers.rb') }.first
  ensure
    keys.each { |key| ENV.delete(key) }
    ENV.update(original)
  end

  def diff_headers(output)
    output.scan(/^(comments|profiles|script attributes) (\d+) \(- Redcarpet/).map { |name, id| "#{name} #{id}" }
  end
end
