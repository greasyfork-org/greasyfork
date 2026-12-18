class ScriptCheckingService
  STRATEGIES = [
    ScriptChecking::LinkChecker,
    ScriptChecking::CodeChecker,
    ScriptChecking::TextChecker,
  ].freeze

  AUTO_REPORTER = 'teppo'.freeze
  CATEGORY_REASONS = {
    'repost' => Report::REASON_UNAUTHORIZED_CODE,
    'obfuscation' => Report::REASON_OBFUSCATED,
    'legal' => Report::REASON_LEGAL_CLAIM,
    'spam' => Report::REASON_SPAM,
  }.freeze

  def self.check(script_version)
    results = STRATEGIES.map { |s| s.check(script_version) }
    [ScriptChecking::Result::RESULT_CODE_BAN, ScriptChecking::Result::RESULT_CODE_BLOCK, ScriptChecking::Result::RESULT_CODE_REVIEW, ScriptChecking::Result::RESULT_CODE_OK].each do |result_code|
      rv = results.select { |result| result.code == result_code }
      return [rv, result_code] if rv.any?
    end
  end

  def self.report_reviews!(script, results)
    results.select { |result| result.code == ScriptChecking::Result::RESULT_CODE_REVIEW }
           .group_by { |result| CATEGORY_REASONS[result.related_object.category] if result.related_object.is_a?(BlockedScriptCode) }
           .each do |category_reason, matches|
      reason = category_reason || Report::REASON_OTHER
      public_reasons = matches.filter_map { |result| result.public_reason.presence }.uniq
      private_reasons = matches.map do |result|
        source = result.related_object
        [source && "#{source.class.name} ##{source.id}", result.private_reason.presence].compact.join(': ')
      end.reject(&:blank?).uniq
      reference_scripts = matches.filter_map do |result|
        origin = result.related_object.originating_script if result.related_object.is_a?(BlockedScriptCode) && reason == Report::REASON_UNAUTHORIZED_CODE
        origin if origin&.language == script.language
      end.uniq
      report = script.reports.unresolved.find_or_initialize_by(auto_reporter: AUTO_REPORTER, reason:)
      report.assign_attributes(
        explanation: public_reasons.presence&.join("\n") || 'Automated script check requires moderator review.',
        explanation_markup: 'text',
        private_explanation: private_reasons.join("\n").truncate_bytes(65_535),
        reference_script: reference_scripts.one? ? reference_scripts.first : nil
      )
      report.save!
    end
  end
end
