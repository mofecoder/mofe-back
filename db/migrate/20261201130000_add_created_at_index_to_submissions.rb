# 管理画面のダッシュボードで期間内の提出を created_at で数えるため。無いとフルスキャンになる
class AddCreatedAtIndexToSubmissions < ActiveRecord::Migration[8.1]
  def change
    add_index :submissions, :created_at
  end
end
