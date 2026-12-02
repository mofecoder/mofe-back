# TLE ノックアウト（TLE になったら残りのテストケースを飛ばす）のための列を追加する。
# - submissions.tle_knockout: この提出でノックアウトするか。worker はこの値だけに従う。
# - problems.tle_knockout: 問題で使えるか（NULL はデフォルト。すべてのテストケースセットが all なら使える）。
class AddTleKnockout < ActiveRecord::Migration[8.1]
  def change
    add_column :submissions, :tle_knockout, :boolean, null: false, default: false
    add_column :problems, :tle_knockout, :boolean, null: true
  end
end
