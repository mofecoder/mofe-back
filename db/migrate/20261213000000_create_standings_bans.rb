class CreateStandingsBans < ActiveRecord::Migration[8.1]
  def change
    create_table :standings_bans do |t|
      t.references :contest, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.datetime :deleted_at
      t.timestamps
      t.index %i[contest_id user_id], unique: true
    end
  end
end
