# 順位表の集計が「問題の提出を時刻の範囲で絞って、時刻順に読む」ので、その複合 index を足す
class AddProblemIdCreatedAtIndexToSubmissions < ActiveRecord::Migration[8.1]
  def change
    add_index :submissions, %i[problem_id created_at]
  end
end
