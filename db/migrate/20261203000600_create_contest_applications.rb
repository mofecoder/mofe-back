# コンテスト開催の申請。承認されるとコンテストが作られ、申請者はそのコンテストの管理者 (と writer) になる。
class CreateContestApplications < ActiveRecord::Migration[8.1]
  def change
    create_table :contest_applications, charset: 'utf8mb4', collation: 'utf8mb4_0900_ai_ci' do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.string :slug, null: false
      t.string :description, limit: 4096
      t.string :kind, null: false, default: 'normal'
      t.integer :standings_mode, null: false, default: 1
      t.integer :penalty_time, null: false, default: 0
      t.datetime :start_at, null: false
      t.datetime :end_at, null: false
      t.text :message
      t.string :status, null: false, default: 'pending'
      t.references :reviewer, foreign_key: { to_table: :users }
      t.datetime :reviewed_at
      t.text :review_comment
      t.references :contest, foreign_key: true
      t.datetime :deleted_at
      t.timestamps
    end
    add_index :contest_applications, :status

    # 申請者と一緒にコンテストの管理者になる人
    create_table :contest_application_admins, charset: 'utf8mb4', collation: 'utf8mb4_0900_ai_ci' do |t|
      t.references :contest_application, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.datetime :deleted_at
      t.timestamps
    end
    add_index :contest_application_admins, %i[contest_application_id user_id], unique: true,
              name: 'index_contest_application_admins_on_application_and_user'
  end
end
