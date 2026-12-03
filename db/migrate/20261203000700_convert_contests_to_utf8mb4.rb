class ConvertContestsToUtf8mb4 < ActiveRecord::Migration[8.1]
  def up
    execute 'ALTER TABLE contests CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci'
  end

  def down
    execute 'ALTER TABLE contests CONVERT TO CHARACTER SET utf8mb3'
  end
end
