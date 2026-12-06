require 'test_helper'
require 'google_analytics'

class StatBanCheckingJobTest < ActiveSupport::TestCase
  test 'no exceptions' do
    assert_no_error_reported do
      GoogleAnalytics.expects(:report_installs).returns({}).at_least_once
      StatBanCheckingJob.perform_inline
    end
  end

  test 'records the discrepancy description on the stat ban' do
    script_id = scripts(:one).id
    first_date_discrepancy = [script_id, 400, 100, 4]
    second_date_discrepancy = [script_id, 500, 100, 5]
    StatBanCheckingJob.expects(:find_discrepancy_data).twice
                      .returns([first_date_discrepancy]).then.returns([second_date_discrepancy])

    StatBanCheckingJob.perform_inline

    stat_ban = StatBan.find_by!(script_id:)
    assert_includes stat_ban.description, 'GF 500 vs. GA 100 installs (5x)'
  end

  test 'finds discrepancies when the ratio is fractional above the threshold' do
    script_id = scripts(:one).id
    date = Date.current
    Script.connection.execute("INSERT INTO install_counts (script_id, install_date, installs) VALUES (#{script_id}, '#{date}', 350)")
    StatBanCheckingJob.expects(:ga_install_data).with(date).returns(script_id => 100)

    assert_equal [script_id], StatBanCheckingJob.find_discrepancies(date)
  end
end
