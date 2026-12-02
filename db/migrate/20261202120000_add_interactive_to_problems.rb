# インタラクティブ問題（S12）のための列を追加する。
# - problems.judge_type: 判定方式（batch / interactive）。
# - problems.interactor_path: interactor のソースの GCS 上のパス（NULL と空文字は「無い」）。
class AddInteractiveToProblems < ActiveRecord::Migration[8.1]
  def change
    add_column :problems, :judge_type, :string, null: false, default: 'batch'
    add_column :problems, :interactor_path, :string, null: true
  end
end
