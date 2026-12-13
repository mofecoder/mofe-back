# frozen_string_literal: true

# 順位表の集計 (Standings::Builder) のキャッシュ。
#
# キーに「提出・参加登録・順位表の BAN の指紋 (件数と最終更新時刻)」を入れるので、提出が増える・ジャッジの結果が変わる・
# 参加登録や BAN の状態が変わると別のキーになり、古い結果は読まれない。
# 指紋に入らないもの (配点やテスターの変更、ユーザー名・レーティングの変更) は、有効期限 (EXPIRES_IN) で反映する。
#
# ジャッジの worker は status を変えるときに submissions.updated_at も更新する。
# 更新しないジャッジがあっても、SUM(point) と COUNT(judge_token) を指紋に入れてあるので、
# 結果 (点数) の変化は拾える。それ以外は有効期限で反映する。
module Standings
  module Cache
    EXPIRES_IN = 1.minute
    RACE_CONDITION_TTL = 5.seconds

    module_function

    # @param contest [Contest]
    # @param view [Symbol] :full / :frozen
    # @return [Hash] Standings::Builder#call の戻り値
    def fetch(contest, exclude_open: false, team_only: false, view: :full)
      key = [
        'standings', contest.id, contest.updated_at.strftime('%s%6N'), view.to_s,
        exclude_open ? 'exclude_open' : 'all', team_only ? 'team_only' : 'individual',
        fingerprint(contest)
      ]
      Rails.cache.fetch(key, expires_in: EXPIRES_IN, race_condition_ttl: RACE_CONDITION_TTL) do
        Standings::Builder.new(contest, exclude_open: exclude_open, team_only: team_only, view: view).call
      end
    end

    # 提出・参加登録・順位表の BAN の件数と最終更新時刻を 1 本の SQL で取る
    # @return [String]
    def fingerprint(contest)
      sql = ActiveRecord::Base.sanitize_sql_array([<<~SQL.squish, { cid: contest.id }])
        SELECT s.c, s.m, s.p, s.j, r.c, r.m, t.c, t.m, tu.c, tu.m, b.c, b.m, b.last_id
        FROM (SELECT COUNT(*) c, MAX(updated_at) m, COALESCE(SUM(point), 0) p, COUNT(judge_token) j
                FROM submissions
               WHERE deleted_at IS NULL
                 AND problem_id IN (SELECT id FROM problems WHERE contest_id = :cid AND deleted_at IS NULL)) s,
             (SELECT COUNT(*) c, MAX(updated_at) m FROM registrations
               WHERE contest_id = :cid AND deleted_at IS NULL) r,
             (SELECT COUNT(*) c, MAX(updated_at) m FROM team_registrations
               WHERE contest_id = :cid AND deleted_at IS NULL) t,
             (SELECT COUNT(*) c, MAX(u.updated_at) m FROM team_registration_users u
                JOIN team_registrations tr ON tr.id = u.team_registration_id
               WHERE tr.contest_id = :cid AND tr.deleted_at IS NULL AND u.deleted_at IS NULL) tu,
             (SELECT COUNT(*) c, MAX(updated_at) m, MAX(id) last_id FROM standings_bans
               WHERE contest_id = :cid AND deleted_at IS NULL) b
      SQL
      row = ActiveRecord::Base.connection.select_rows(sql).first
      row.map { |v| v.respond_to?(:strftime) ? v.strftime('%s%6N') : v.to_s }.join('-')
    end
  end
end
