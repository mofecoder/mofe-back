# 問題ごとの解説（Markdown）。コンテストの解説の URL (contests.editorial_url) とは別に持つ。
class AddEditorialToProblems < ActiveRecord::Migration[8.1]
  def change
    add_column :problems, :editorial, :text, null: true
  end
end
