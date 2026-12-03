# User に :confirmable を足すため、既存のユーザーを確認済みにする。
# 確認済みにしないと、ログインできなくなる。
class ConfirmExistingUsers < ActiveRecord::Migration[8.1]
  def up
    execute 'UPDATE users SET confirmed_at = created_at WHERE confirmed_at IS NULL'
  end

  def down; end
end
