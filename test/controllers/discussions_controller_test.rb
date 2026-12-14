require 'test_helper'

class DiscussionsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include ActiveJob::TestHelper

  test 'others commented last lists discussions on my scripts and discussions I commented on' do
    author = users(:one)
    asker = users(:geoff)
    on_my_script = discussions(:script_discussion)
    commented_on = discussions(:non_script_discussion)
    commented_on.update_columns(stat_last_replier_id: users(:consumer).id)

    # The author of the script replied last to a question: the asker sees it, the author doesn't.
    on_my_script.update_columns(stat_last_replier_id: author.id)

    sign_in author
    get discussions_path(locale: :en, me: 'last_by_others')
    assert_response :ok
    assert_not_includes listed_discussion_ids, on_my_script.id
    assert_includes listed_discussion_ids, commented_on.id

    sign_out author
    sign_in asker
    get discussions_path(locale: :en, me: 'last_by_others')
    assert_response :ok
    assert_includes listed_discussion_ids, on_my_script.id
    assert_not_includes listed_discussion_ids, commented_on.id

    # Someone else replied last on the author's script.
    on_my_script.update_columns(stat_last_replier_id: asker.id)
    sign_out asker
    sign_in author
    get discussions_path(locale: :en, me: 'last_by_others')
    assert_response :ok
    assert_includes listed_discussion_ids, on_my_script.id
  end

  test 'others commented last limits a search to the same discussions' do
    author = users(:one)
    discussions(:script_discussion).update_columns(stat_last_replier_id: users(:geoff).id)
    discussions(:non_script_discussion).update_columns(stat_last_replier_id: users(:consumer).id)
    expected_ids = Discussion.last_comment_by_others(author).pluck(:id)
    assert_includes expected_ids, discussions(:script_discussion).id
    assert_includes expected_ids, discussions(:non_script_discussion).id

    stub_es(Comment)
    search_results = Comment.search
    Comment.expects(:search).with { |_query, options| Array(options[:where][:discussion_id]).sort == expected_ids.sort }.returns(search_results)

    sign_in author
    get discussions_path(locale: :en, me: 'last_by_others', q: 'example')
    assert_response :ok
  end

  test 'does not queue a check for a new user rating after three discussions' do
    user = users(:consumer)
    user.update!(created_at: 1.day.ago)
    3.times do
      discussion = discussions(:script_discussion).dup
      discussion.poster = user
      discussion.save!
    end
    sign_in user
    get help_allowed_markup_path(locale: :en)
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

    assert_no_enqueued_jobs(only: CommentSpamCheckJob) do
      post script_discussions_path(script_id: scripts(:one), locale: :en), params: {
        authenticity_token: token,
        discussion: { rating: Discussion::RATING_BAD, comments_attributes: { '0' => { text: 'a review', text_markup: 'html' } } },
      }
    end
    assert_response :redirect
  end

  test 'mark all read only marks the discussions in the current filter' do
    author = users(:one)
    on_my_script = discussions(:script_discussion)
    elsewhere = discussions(:non_script_discussion)
    sign_in author

    get discussions_path(locale: :en, me: 'script')
    assert_response :ok
    link = response.parsed_body.at_css('.discussion-actions a')
    token = response.parsed_body.at_css('meta[name="csrf-token"]')['content']

    assert_no_changes -> { author.reload.discussions_read_since } do
      post link['href'], params: { authenticity_token: token }
    end
    assert_response :redirect

    assert DiscussionRead.exists?(user_id: author.id, discussion_id: on_my_script.id)
    assert_not DiscussionRead.exists?(user_id: author.id, discussion_id: elsewhere.id)
  end

  private

  def listed_discussion_ids
    response.parsed_body.css('a[href*="/discussions/"]').filter_map { |a| a['href'][%r{/discussions/(?:[\w-]+/)?(\d+)}, 1]&.to_i }
  end
end
