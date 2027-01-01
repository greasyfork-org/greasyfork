require 'test_helper'

class HomeControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  test 'URL markup preview reports HTTP errors' do
    get help_allowed_markup_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    http_response = stub(code: '404', message: 'Not Found')
    SsrfFilter.expects(:get).returns(http_response)

    post preview_markup_url(locale: :en), params: { url: 'true', text: 'https://example.com/missing', markup: 'html', authenticity_token: token }

    assert_response :success
    assert_includes response.body, '404 Not Found'
  end

  test 'any user gets commonmarker for markup previews by default and can select redcarpet with the URL parameter' do
    get help_allowed_markup_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post preview_markup_path(locale: :en), params: { text: '~old~', markup: 'markdown', authenticity_token: token }
    assert_includes response.body, '<del>old</del>'

    sign_in users(:one)
    get help_allowed_markup_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post preview_markup_path(locale: :en), params: { text: '~old~', markup: 'markdown', authenticity_token: token }
    assert_includes response.body, '<del>old</del>'

    sign_out users(:one)
    sign_in users(:mod)
    get help_allowed_markup_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']
    post preview_markup_path(locale: :en, commonmarker: '0'), params: { text: '~old~', markup: 'markdown', authenticity_token: token }
    assert_includes response.body, '~old~'

    post preview_markup_path(locale: :en), params: { text: '~old~', markup: 'markdown', authenticity_token: token }
    assert_includes response.body, '<del>old</del>'
  end

  test 'rendered profiles use commonmarker by default and redcarpet with the URL parameter' do
    user = users(:one)
    user.update!(profile: '~old~', profile_markup: 'markdown')

    get user_path(user, locale: :en)
    assert_includes response.body, '<del>old</del>'

    get user_path(user, locale: :en, commonmarker: '0')
    assert_includes response.body, '~old~'

    sign_in users(:consumer)
    get user_path(user, locale: :en)
    assert_includes response.body, '<del>old</del>'
  end
end
