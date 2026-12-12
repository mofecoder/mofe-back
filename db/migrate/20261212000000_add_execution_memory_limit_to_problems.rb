class AddExecutionMemoryLimitToProblems < ActiveRecord::Migration[8.1]
  def change
    add_column :problems, :execution_memory_limit, :integer, null: false, default: 1024
  end
end
