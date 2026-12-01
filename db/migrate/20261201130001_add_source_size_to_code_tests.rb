# コードテストのソースは GCS に置いたまま、管理画面で保存量を見るためにサイズ（バイト）だけを記録する。
# NULL は不明（この列を足す前の行）
class AddSourceSizeToCodeTests < ActiveRecord::Migration[8.1]
  def change
    add_column :code_tests, :source_size, :bigint, null: true
  end
end
