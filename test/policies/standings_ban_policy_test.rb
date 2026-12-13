require 'test_helper'

class StandingsBanPolicyTest < ActiveSupport::TestCase
  test "only site and contest admins can manage standings bans" do
    contest = contests(:active_contest)
    member = users(:member_user)
    contest.registrations.create!(user: member)
    check = lambda do |user, allowed|
      policy = StandingsBanPolicy.new(user, contest)
      %i[index? create? destroy?].each { |action| assert_equal allowed, policy.public_send(action) }
    end
    check.call(nil, false)
    check.call(users(:admin_user), true)
    check.call(users(:writer_user), false)
    check.call(member, false)
    TesterRelation.create!(problem: problems(:writer_problem), user: member, approved: true)
    check.call(member, false)
    contest.contest_admins.create!(user: member)
    check.call(member, true)
  end
end
