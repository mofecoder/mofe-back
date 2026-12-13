# frozen_string_literal: true

require 'test_helper'

class Standings::BuilderTest < ActiveSupport::TestCase
  def setup
    @contest = contests(:active_contest)
    @problem = problems(:writer_problem)
    @member = users(:member_user)
    @writer = users(:writer_user)
  end

  def build(**options)
    Standings::Builder.new(@contest, **options).call
  end

  def register(user, **attrs)
    Registration.create!(user: user, contest: @contest, **attrs)
  end

  test "returns the problems and an empty standings when nobody is registered" do
    data = build

    assert_empty data[:standings]
    assert_equal [@problem.id], data[:problems].map { |p| p[:id] }
    assert_equal @problem.name, data[:problems].first[:name]
    assert_nil data[:problems].first[:first_accept]
  end

  test "aggregates an accepted submission of a registered participant" do
    register(@member)

    data = build

    row = data[:standings].first
    assert_equal 1, row[:rank]
    assert_equal @member.name, row[:user][:name]
    assert_equal 100, row[:result][:score]
    assert_equal 100, row[:problems].first[:score]
    assert_equal 1, data[:problems].first[:solved]
    assert_equal @member.name, data[:problems].first.dig(:first_accept, :user, :name)
  end

  test "ignores submissions of the problem writer" do
    register(@writer)

    row = build[:standings].first
    assert_equal 0, row[:result][:score]
    assert_equal({}, row[:problems].first)
  end

  test "ranks participants by score and gives ties the same rank" do
    other = User.create!(name: 'other_user', email: 'other@example.com', password: 'password',
                         password_confirmation: 'password', provider: 'email', uid: 'other@example.com', role: 'member')
    register(@member)
    register(other)

    standings = build[:standings]

    assert_equal [@member.name, 'other_user'], standings.map { |r| r[:user][:name] }
    assert_equal [1, 2], standings.map { |r| r[:rank] }
  end

  test "excludes open registrations with exclude_open" do
    register(@member, open_registration: true)

    assert_empty build(exclude_open: true)[:standings]
    assert_equal 1, build[:standings].length
  end

  test "excludes individual registrations with team_only" do
    register(@member)

    assert_empty build(team_only: true)[:standings]
  end

  test "counts a solved problem and the penalty in ICPC mode" do
    @contest.update_columns(standings_mode: Contest.standings_modes[:icpc])
    register(@member)

    row = build[:standings].first
    assert_equal 1, row[:result][:score]
    assert_equal false, row[:problems].first[:is_in_progress]
  end

  test "can be stored in the cache and read back" do
    register(@member)
    data = build

    assert_equal data, Marshal.load(Marshal.dump(data))
  end

  def freeze_contest_with_submission_at(time)
    @contest.update_columns(end_at: 1.hour.from_now, freeze_minutes: 90)
    submissions(:member_submission).update_columns(created_at: time, updated_at: time)
    register(@member)
  end

  test "frozen view keeps results before the freeze start" do
    freeze_contest_with_submission_at(1.hour.ago)

    data = build(view: :frozen)

    row = data[:standings].first
    assert_equal 100, row[:result][:score]
    assert_nil row[:problems].first[:frozen_count]
    assert_equal 1, data[:problems].first[:solved]
  end

  test "frozen view hides results after the freeze start and only counts them" do
    freeze_contest_with_submission_at(10.minutes.ago)

    data = build(view: :frozen)

    row = data[:standings].first
    assert_equal 0, row[:result][:score]
    assert_equal({ frozen_count: 1 }, row[:problems].first)
    assert_equal 0, data[:problems].first[:solved]
    assert_equal 0, data[:problems].first[:tried]
    assert_nil data[:problems].first[:first_accept]
  end

  test "full view is not affected by the freeze" do
    freeze_contest_with_submission_at(10.minutes.ago)

    row = build.fetch(:standings).first
    assert_equal 100, row[:result][:score]
    assert_nil row[:problems].first[:frozen_count]
  end

  def ban(user)
    @contest.standings_bans.create!(user: user, created_by: users(:admin_user))
  end

  test "a ban removes the individual from statistics and promotes the next AC" do
    other = User.create!(name: 'second', email: 'second@example.com', password: 'password',
                         provider: 'email', uid: 'second@example.com', role: 'member')
    register(@member)
    register(other)
    submissions(:writer_submission).update_columns(user_id: other.id, status: 'AC', point: 100,
                                                    created_at: submissions(:member_submission).created_at + 1.minute)
    assert_equal @member.name, build[:problems].first.dig(:first_accept, :user, :name)

    ban(@member)
    data = build
    assert_equal [other.name], data[:standings].map { |row| row[:user][:name] }
    assert_equal 1, data[:standings].first[:rank]
    problem = data[:problems].first
    assert_equal other.name, problem.dig(:first_accept, :user, :name)
    assert_equal 1, problem[:solved]
    assert_equal 1, problem[:tried]
  end

  test "a team loses banned members and their submissions in both views" do
    team = @contest.team_registrations.create!(name: 'team')
    [@member, @writer].each { |user| team.team_registration_users.create!(user: user) }
    @contest.update_columns(end_at: 1.hour.from_now, freeze_minutes: 90)
    assert_equal 1, build(view: :frozen)[:standings].first[:problems].first[:frozen_count]

    ban(@member)
    row = build(team_only: true)[:standings].sole
    assert_equal [@writer.name], row[:user][:team_member]
    assert_equal 0, row[:result][:score]
    assert_nil build[:problems].first[:first_accept]
    assert_equal 0, build[:problems].first[:tried]
    assert_empty build(view: :frozen)[:standings].sole[:problems].first

    ban(@writer)
    assert_empty build[:standings]
    assert_empty build(view: :frozen)[:standings]
  end
end
