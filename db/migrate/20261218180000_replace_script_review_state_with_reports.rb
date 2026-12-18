class ReplaceScriptReviewStateWithReports < ActiveRecord::Migration[8.1]
  def change
    change_table :scripts, bulk: true do |t|
      t.remove_index :review_state
      t.remove :review_state, type: :string, default: 'not_required', null: false
    end
  end
end
