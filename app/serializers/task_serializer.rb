class TaskSerializer < ContestTaskSerializer
  attributes :execution_time_limit, :execution_memory_limit, :statement, :constraints, :partial_scores,
             :input_format, :output_format, :samples, :tle_knockout, :judge_type

  # この問題で TLE ノックアウトを選べるか
  def tle_knockout
    object.tle_knockout_enabled?
  end
end
