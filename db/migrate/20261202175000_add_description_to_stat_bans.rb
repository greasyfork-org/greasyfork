class AddDescriptionToStatBans < ActiveRecord::Migration[8.1]
  def change
    add_column :stat_bans, :description, :text
  end
end
