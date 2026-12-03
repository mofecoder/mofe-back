require 'test_helper'

class ContestTest < ActiveSupport::TestCase
  def build_contest(**attrs)
    Contest.new({ name: 'C', slug: 'c-test', kind: 'normal',
                  start_at: 1.day.ago, end_at: 1.day.from_now }.merge(attrs))
  end

  test "valid with start_at and end_at" do
    assert build_contest.valid?
  end

  test "requires start_at" do
    c = build_contest(start_at: nil)
    assert_not c.valid?
    assert c.errors.of_kind?(:start_at, :blank)
  end

  test "requires end_at" do
    c = build_contest(end_at: nil)
    assert_not c.valid?
    assert c.errors.of_kind?(:end_at, :blank)
  end

  test "end_at must be after start_at" do
    t = Time.zone.now
    assert_not build_contest(start_at: t, end_at: t).valid?
    assert_not build_contest(start_at: t, end_at: t - 1.hour).valid?
  end


  # --- teammate_user_ids ---

  test "teammate_user_ids returns [] when not in a team or nil" do
    contest = contests(:active_contest)
    assert_equal [], contest.teammate_user_ids(users(:member_user))
    assert_equal [], contest.teammate_user_ids(nil)
  end

  test "teammate_user_ids returns all members including self, excluding discarded" do
    contest = contests(:active_contest)
    other = User.create!(
      name: 'mate', email: 'mate@example.com', password: 'password', password_confirmation: 'password',
      provider: 'email', uid: 'mate@example.com', role: 'member'
    )
    gone = User.create!(
      name: 'gone', email: 'gone@example.com', password: 'password', password_confirmation: 'password',
      provider: 'email', uid: 'gone@example.com', role: 'member'
    )
    team = TeamRegistration.create!(contest: contest, name: 'team_a', passphrase: 'pass')
    [users(:member_user), other, gone].each { |u| team.team_registration_users.create!(user: u) }
    team.team_registration_users.find_by!(user: gone).discard

    assert_equal [users(:member_user).id, other.id].sort, contest.teammate_user_ids(users(:member_user)).sort
  end

  def freezing_contest(**attrs)
    contests(:active_contest).tap do |contest|
      contest.update_columns(start_at: 1.day.ago, end_at: 1.hour.from_now, **attrs)
    end
  end

  test "frozen? is false without a freeze setting" do
    assert_not freezing_contest(freeze_minutes: nil).frozen?
    assert_not freezing_contest(freeze_minutes: 0).frozen?
  end

  test "frozen? is true from the freeze start until the contest is released manually" do
    contest = freezing_contest(freeze_minutes: 90)

    assert contest.frozen?
    assert_not contest.frozen?(contest.freeze_at - 1.second)
    assert contest.frozen?(contest.end_at + 1.day)
  end

  test "frozen? ends at unfreeze_at" do
    contest = freezing_contest(freeze_minutes: 90, unfreeze_at: 5.minutes.ago)

    assert_not contest.frozen?
    assert contest.frozen?(10.minutes.ago)
  end

  test "results_public? needs the contest to be ended and not frozen" do
    contest = freezing_contest(freeze_minutes: 90)
    assert_not contest.results_public?

    contest.update_columns(end_at: 1.minute.ago, unfreeze_at: nil)
    assert_not contest.results_public?

    contest.update_columns(unfreeze_at: Time.current)
    assert contest.results_public?

    contest.update_columns(freeze_minutes: nil, unfreeze_at: nil)
    assert contest.results_public?
  end

  test "freeze_minutes must not exceed the contest length" do
    contest = contests(:active_contest)
    contest.freeze_minutes = 3 * 24 * 60
    assert_not contest.valid?
    contest.freeze_minutes = -1
    assert_not contest.valid?
    contest.freeze_minutes = 60
    assert contest.valid?
  end

  test "slug must be present and unique" do
    contest = contests(:active_contest).dup
    contest.slug = contests(:ended_contest).slug
    assert_not contest.valid?

    contest.slug = ''
    assert_not contest.valid?

    contest.slug = 'brand-new-contest'
    assert contest.valid?
  end
end
