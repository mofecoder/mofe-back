# Solid Cache のテーブル (Solid Cache の cache_schema.rb を、アプリと同じ DB に作るようにしたもの)。
# production の cache_store を :solid_cache_store にする。順位表のキャッシュと rate_limit のカウンタが入る。
class CreateSolidCacheEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :solid_cache_entries do |t|
      t.binary :key, limit: 1024, null: false
      t.binary :value, limit: 536_870_912, null: false
      t.datetime :created_at, null: false
      t.bigint :key_hash, null: false
      t.integer :byte_size, null: false

      t.index :byte_size
      t.index %i[key_hash byte_size]
      t.index :key_hash, unique: true
    end
  end
end
