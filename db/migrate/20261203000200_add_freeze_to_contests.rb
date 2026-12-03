# 順位表の凍結のための列を追加する。
# - contests.freeze_minutes: 終了の何分前から凍結するか（NULL と 0 は凍結しない）。
# - contests.unfreeze_at: 凍結を解除する時刻（NULL なら手動で解除するまで凍結のまま）。
class AddFreezeToContests < ActiveRecord::Migration[8.1]
  def change
    add_column :contests, :freeze_minutes, :integer, null: true
    add_column :contests, :unfreeze_at, :datetime, null: true
  end
end
