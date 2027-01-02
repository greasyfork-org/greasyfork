require 'test_helper'

class DefunctSiteJobTest < ActiveSupport::TestCase
  setup do
    @script = scripts(:example_com_application)
    @suggestion = DefunctSite.suggest!('example.com', users(:one))
    @suggestion.review!('accepted', users(:admin))
  end

  test 'the cleanup runs at the one week boundary, not before' do
    travel_to @suggestion.reviewed_at + 1.week - 1.second, with_usec: true do
      DefunctSiteJob.perform_inline
      assert_not @script.reload.deleted?
    end
    travel_to @suggestion.reviewed_at + 1.week, with_usec: true do
      DefunctSiteJob.perform_inline
      assert @script.reload.deleted?
    end
  end

  test 'rejecting an accepted site prevents its scheduled cleanup' do
    @suggestion.review!('rejected', users(:admin))
    travel 2.weeks do
      DefunctSiteJob.perform_inline
      assert_not @script.reload.deleted?
    end
    assert_nil @suggestion.reload.cleanup_finished_at
  end

  test 'rejecting a site after its grace period prevents unprocessed cleanup' do
    @suggestion.update!(reviewed_at: 8.days.ago)
    @suggestion.review!('rejected', users(:admin))
    DefunctSiteJob.perform_inline
    assert_not @script.reload.deleted?
    assert_nil @suggestion.reload.cleanup_finished_at
  end

  test 'rejecting a site after cleanup does not restore deleted scripts' do
    @suggestion.update!(reviewed_at: 8.days.ago)
    DefunctSiteJob.perform_inline
    assert @script.reload.deleted?
    @suggestion.review!('rejected', users(:admin))
    DefunctSiteJob.perform_inline
    assert @script.reload.deleted?
  end

  test 'a rejected site prevents cleanup of scripts also targeting another accepted site' do
    other = SiteApplication.create!(text: 'example.org', domain_text: 'example.org')
    ScriptAppliesTo.create!(script: @script, site_application: other)
    second = DefunctSite.suggest!('example.org', users(:one))
    second.review!('accepted', users(:admin))
    @suggestion.update!(reviewed_at: 8.days.ago)
    second.update!(reviewed_at: 8.days.ago)
    @suggestion.review!('rejected', users(:admin))
    DefunctSiteJob.perform_inline
    assert_not @script.reload.deleted?
  end

  test 'deletes only when every applicable domain has completed its grace period' do
    other = SiteApplication.create!(text: 'example.org', domain_text: 'example.org')
    ScriptAppliesTo.create!(script: @script, site_application: other, tld_extra: true)
    @suggestion.update!(reviewed_at: 8.days.ago)
    DefunctSiteJob.perform_inline
    assert_not @script.reload.deleted?

    second = DefunctSite.suggest!('example.org', users(:one))
    second.review!('accepted', users(:admin))
    DefunctSiteJob.perform_inline
    assert_not @script.reload.deleted?

    second.update!(reviewed_at: 8.days.ago)
    DefunctSiteJob.perform_inline
    assert @script.reload.deleted?
    assert @script.deleted_at
  end

  test 'does not delete scripts with non-domain applicability' do
    application = SiteApplication.create!(text: '/example.*/')
    ScriptAppliesTo.create!(script: @script, site_application: application)
    @suggestion.update!(reviewed_at: 8.days.ago)
    DefunctSiteJob.perform_inline
    assert_not @script.reload.deleted?
  end

  test 'uses stored site applications even for user styles with global rules' do
    @script.update_column(:language, 'css')
    code = @script.newest_saved_script_version.script_code
    code.update!(code: '@-moz-document domain("example.com") { body { color: red } } body { color: blue }')
    @suggestion.update!(reviewed_at: 8.days.ago)
    DefunctSiteJob.perform_inline
    assert @script.reload.deleted?
  end
end
