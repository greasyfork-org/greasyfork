require 'test_helper'

class AccessibleMarkupTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'pages have one main landmark and named header controls' do
    get script_path(scripts(:one), locale: :en)
    assert_response :ok
    page = response.parsed_body

    assert_equal 1, page.css('main').count
    assert_equal 'Greasy Fork', page.at_css('#site-name a')['aria-label']
    assert_equal 'Language', page.at_css('select.language-selector-locale')['aria-label']
  end

  test 'the forum language filter has a name' do
    get discussions_path(locale: :en)
    assert_response :ok

    assert_equal 'Language', response.parsed_body.at_css('#discussion-locale')['aria-label']
  end

  test 'the code view can be reached and scrolled with the keyboard' do
    get show_code_script_path(scripts(:one), locale: :en)
    assert_response :ok
    container = response.parsed_body.at_css('.code-container')

    assert_equal '0', container['tabindex']
    assert_equal 'region', container['role']
    assert_equal 'Code', container['aria-label']
  end

  test 'screenshot thumbnails are numbered' do
    script_version = scripts(:one).newest_saved_script_version
    %w[first.png second.png].each do |filename|
      script_version.attachments.attach(io: Rails.root.join('test/fixtures/files/blacklogo16.png').open, filename:, content_type: 'image/png')
    end

    get script_path(scripts(:one), locale: :en)
    assert_response :ok

    assert_equal ['Screenshot 1', 'Screenshot 2'], response.parsed_body.css('.user-screenshots img').pluck('alt')
  end

  test 'text attachments do not change the screenshot numbers in the edit form' do
    comment = comments(:non_script_comment)
    comment.update_columns(created_at: Time.current)
    %w[first.txt first.png second.txt second.png].each do |filename|
      if filename.end_with?('.txt')
        comment.attachments.attach(io: StringIO.new('plain text'), filename:, content_type: 'text/plain')
      else
        comment.attachments.attach(io: Rails.root.join('test/fixtures/files/blacklogo16.png').open, filename:, content_type: 'image/png')
      end
    end

    sign_in comment.poster
    get comment.discussion.path(locale: :en)
    assert_response :ok
    page = response.parsed_body

    attachment_kinds = page.css('.remove-attachment').map { |entry| entry.at_css('img') ? 'image' : 'text' }
    assert_equal %w[text image text image], attachment_kinds
    assert_equal ['Screenshot 1', 'Screenshot 2'], page.css('.user-screenshots img').pluck('alt')
    assert_equal ['Screenshot 1', 'Screenshot 2'], page.css('.remove-attachments img').pluck('alt')
  end

  test 'the version comparison radios have names that tell versions with the same number apart' do
    script = scripts(:one)
    previous_version = script.newest_saved_script_version
    newest_version = previous_version.dup
    newest_version.code = "#{previous_version.code}\nfoo();"
    newest_version.rewritten_code = "#{previous_version.rewritten_code}\nfoo();"
    script.apply_from_script_version(newest_version)
    newest_version.save!(validate: false)
    script.save!
    newest_version.update_columns(created_at: previous_version.created_at + 1.day)
    newest_date, previous_date = [newest_version, previous_version].map { |version| I18n.l(version.reload.created_at, format: :long) }

    get script_script_versions_path(script, locale: :en)
    assert_response :ok
    page = response.parsed_body

    assert_equal ["Compare v1 (#{newest_date})", "Compare v1 (#{previous_date})"], page.css('input[name="v1"]').pluck('aria-label')
    assert_equal ["Compare with v1 (#{newest_date})", "Compare with v1 (#{previous_date})"], page.css('input[name="v2"]').pluck('aria-label')
  end

  test 'the version history still works when a version has no date' do
    script = scripts(:one)
    previous_version = script.newest_saved_script_version
    newest_version = previous_version.dup
    newest_version.code = "#{previous_version.code}\nfoo();"
    newest_version.rewritten_code = "#{previous_version.rewritten_code}\nfoo();"
    script.apply_from_script_version(newest_version)
    newest_version.save!(validate: false)
    script.save!
    previous_version.update_columns(created_at: nil)

    get script_script_versions_path(script, locale: :en)
    assert_response :ok

    assert_equal 'Compare v1 (?)', response.parsed_body.css('input[name="v1"]').last['aria-label']
  end
end
