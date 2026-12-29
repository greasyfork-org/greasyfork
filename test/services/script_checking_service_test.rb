require 'test_helper'

class ScriptCheckingServiceTest < ActiveSupport::TestCase
  test 'not blocked' do
    assert_equal ScriptChecking::Result::RESULT_CODE_OK, check_script('https://example.com/this-is-ok').last
  end

  test 'directly blocked' do
    result = check_script('https://example.com/unique-test-value')
    assert_equal ScriptChecking::Result::RESULT_CODE_BAN, result.last
    assert_equal 'Test value', result.first.first.public_reason
  end

  test 'review reports use code categories and retain matching details' do
    script = scripts(:one)
    blocked_code = blocked_script_codes(:reviewable)
    {
      repost: Report::REASON_UNAUTHORIZED_CODE,
      obfuscation: Report::REASON_OBFUSCATED,
      legal: Report::REASON_LEGAL_CLAIM,
      spam: Report::REASON_SPAM,
      nil => Report::REASON_OTHER,
    }.each do |category, reason|
      blocked_code.update!(category:, originating_script: scripts(:two))
      result = ScriptChecking::Result.new(ScriptChecking::Result::RESULT_CODE_REVIEW, 'Public reason', 'Private reason', blocked_code)
      ScriptCheckingService.report_reviews!(script, [result])
      report = script.reports.find_by!(auto_reporter: ScriptCheckingService::AUTO_REPORTER, reason:)
      assert_equal 'Public reason', report.explanation
      assert_includes report.private_explanation, "BlockedScriptCode ##{blocked_code.id}: Private reason"
      if category == :repost
        assert_equal scripts(:two), report.reference_script
      else
        assert_nil report.reference_script
      end
    end
  end

  test 'review reports combine matching text and avoid duplicate pending reports' do
    script = scripts(:one)
    text = blocked_script_texts(:first)
    result = ScriptChecking::Result.new(ScriptChecking::Result::RESULT_CODE_REVIEW, text.public_reason, text.private_reason, text)
    assert_difference -> { script.reports.count }, 1 do
      2.times { ScriptCheckingService.report_reviews!(script, [result]) }
    end
    report = script.reports.find_by!(auto_reporter: 'teppo')
    assert_equal Report::REASON_OTHER, report.reason
    assert_equal text.public_reason, report.explanation
    assert_includes report.private_explanation, text.private_reason
    assert_not report.awaiting_response?
    report.update!(result: Report::RESULT_DISMISSED)
    assert_difference -> { script.reports.count }, 1 do
      ScriptCheckingService.report_reviews!(script, [result])
    end
  end

  test 'review reports omit incompatible reference scripts' do
    script = scripts(:one)
    origin = scripts(:two)
    origin.update_columns(language: script.js? ? 'css' : 'js')
    blocked_code = blocked_script_codes(:reviewable)
    blocked_code.update!(category: :repost, originating_script: origin)
    result = ScriptChecking::Result.new(ScriptChecking::Result::RESULT_CODE_REVIEW, 'Copied code', 'Match', blocked_code)

    ScriptCheckingService.report_reviews!(script, [result, result])

    report = script.reports.find_by!(auto_reporter: ScriptCheckingService::AUTO_REPORTER)
    assert_equal Report::REASON_UNAUTHORIZED_CODE, report.reason
    assert_nil report.reference_script
  end

  def check_script(url)
    script_version = ScriptVersion.new(code: "location.href = '#{url}'", script: Script.new)
    ScriptCheckingService.check(script_version)
  end
end
