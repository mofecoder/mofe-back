# frozen_string_literal: true

# judge の worker（judge リポジトリの worker が起動時に行を作り、heartbeat_at を更新し続ける）。
# Rails からは読むだけ。論理削除の列が無いので ActiveRecord::Base を継承する
class JudgeWorker < ActiveRecord::Base
  # heartbeat がこの時間以内なら生きているとみなす（judge 側の queue.rs と同じ閾値）
  ALIVE_WITHIN = 90.seconds

  scope :alive, -> { where(heartbeat_at: ALIVE_WITHIN.ago..) }

  def alive?(now = Time.current)
    heartbeat_at >= now - ALIVE_WITHIN
  end
end
