# お知らせを質問（clarification）の一種として持つ。
# - clarifications.kind: question（質問）/ announcement（お知らせ）。既存の行はすべて question。
# - question を text にし、絵文字を使えるよう utf8mb4 にする（お知らせは長く、絵文字も使うため）。
# rollback では question を string に戻すので、255 文字を超える行があると失敗する。文字コードは戻さない。
class AddKindToClarifications < ActiveRecord::Migration[8.1]
  def up
    execute 'ALTER TABLE clarifications CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci'
    add_column :clarifications, :kind, :string, null: false, default: 'question'
    change_column :clarifications, :question, :text, null: false
  end

  def down
    change_column :clarifications, :question, :string, null: false
    remove_column :clarifications, :kind
  end
end
