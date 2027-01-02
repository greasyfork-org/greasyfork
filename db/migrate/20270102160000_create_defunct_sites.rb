class CreateDefunctSites < ActiveRecord::Migration[8.1]
  def change
    create_table :defunct_sites do |t|
      t.string :domain, null: false, limit: 150
      t.references :suggester, null: true, foreign_key: { to_table: :users }
      t.references :reviewer, null: true, foreign_key: { to_table: :users }
      t.integer :status, null: false, default: 0
      t.datetime :reviewed_at
      t.datetime :cleanup_finished_at
      t.timestamps
    end
    add_index :defunct_sites, :domain, unique: true
  end
end
