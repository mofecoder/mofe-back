class CreateCodeTest < ActiveRecord::Migration[8.1]
  def change
    create_table :code_tests do |t|
      t.references :contest, null: true
      t.references :user, null: false

      # ソースの置き場所（source バケットの code_test_sources/<uuid>）
      t.string :path, null: false
      # Rails が WJ で作り、judge の worker が CP → WIP → OK / CE / TLE / MLE / OLE / RE / IE にする
      t.string :status, null: false, limit: 16
      t.string :lang, null: false
      # 標準入力は 100,000 文字まで。出力は worker が先頭 100,000 文字を書く
      t.text :standard_in, limit: 100000
      t.text :standard_out, limit: 100000
      t.text :standard_error, limit: 100000
      # 出力の元のバイト数（NULL は不明）
      t.bigint :stdout_size
      t.bigint :stderr_size
      # CE のときだけ入る
      t.text :compile_error
      # OK で 0、RE で終了コード（シグナルは 128 + 番号）、TLE / MLE は NULL
      t.integer :exit_code
      t.integer :execution_time
      t.integer :execution_memory

      # judge の worker が行を取るためのリース
      t.string :judge_token, limit: 26
      t.string :judge_worker, limit: 64
      t.datetime :lease_until, precision: 6
      t.integer :judge_attempts, limit: 1, null: false, default: 0

      t.timestamps
    end
    add_index :code_tests, [:status, :created_at]
    add_index :code_tests, :judge_token, unique: true
    add_index :code_tests, :lease_until
  end
end
