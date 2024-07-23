class CreateCodeTest < ActiveRecord::Migration[6.1]
  def change
    create_table :code_tests do |t|
      t.references :contest, null: true
      t.references :user, null: false

      t.string :path, null: false
      t.string :status, null: false, limit: 16
      t.string :lang, null: false
      t.text :standard_in, limit: 100000
      t.text :standard_out, limit: 100000
      t.text :standard_error, limit: 100000
      t.integer :execution_time
      t.integer :execution_memory

      t.timestamps
    end
  end
end
