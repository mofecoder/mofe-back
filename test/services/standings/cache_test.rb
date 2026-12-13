require 'test_helper'

class Standings::CacheTest < ActiveSupport::TestCase
  test "ban and removal immediately change cached standings" do
    contest = contests(:active_contest)
    user = users(:member_user)
    contest.registrations.create!(user: user)
    original = Standings::Cache.fingerprint(contest)
    assert_equal 1, Standings::Cache.fetch(contest)[:standings].size

    ban = contest.standings_bans.create!(user: user, created_by: users(:admin_user))
    banned = Standings::Cache.fingerprint(contest)
    assert_not_equal original, banned
    assert_empty Standings::Cache.fetch(contest)[:standings]

    ban.destroy!
    assert_not_equal banned, Standings::Cache.fingerprint(contest)
    assert_equal 1, Standings::Cache.fetch(contest)[:standings].size
  end
end
