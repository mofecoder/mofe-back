class ProblemDetailSerializer < UnsetProblemSerializer
  attributes :contest, :slug, :execution_time_limit, :execution_memory_limit, :statement,
             :submission_limit_1, :submission_limit_2,
             :constraints, :partial_scores,
             :input_format, :output_format, :checker_path, :samples, :testers,
             :tle_knockout, :tle_knockout_enabled,
             :judge_type, :interactor_path, :editorial, :can_edit

  def can_edit
    Api::ProblemPolicy.new(scope, object).update?
  end

  def contest
    object.contest && ContestSerializer.new(object.contest)
  end

  # TLE ノックアウトを実際に使えるか（tle_knockout が NULL なら、すべてのセットが all のとき使える）
  def tle_knockout_enabled
    object.tle_knockout_enabled?
  end

  def testers
    object.testers.map(&:name)
  end
end
