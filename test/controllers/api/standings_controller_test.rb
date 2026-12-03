# frozen_string_literal: true

require 'test_helper'

class Api::StandingsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
    @contest = contests(:active_contest)
    @problem = problems(:writer_problem)
  end

  # --- index ---

  test "index returns 200 for anonymous users" do
    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success

    body = JSON.parse(response.body)
    assert_kind_of Array, body['problems']
    assert_kind_of Array, body['standings']
  end

  test "index returns an empty standings list when nobody is registered" do
    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success
    assert_empty JSON.parse(response.body)['standings']
  end

  test "index hides the problem name from users without permission" do
    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success

    problem = JSON.parse(response.body)['problems'].first
    assert_equal @problem.slug, problem['slug']
    assert_nil problem['name']
  end

  test "index exposes the problem name to the writer" do
    sign_in_as @writer
    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success
    assert_equal @problem.name, JSON.parse(response.body)['problems'].first['name']
  end

  test "index lists registered participants" do
    Registration.create!(user: @member, contest: @contest)

    sign_in_as @member
    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success

    standings = JSON.parse(response.body)['standings']
    assert_equal 1, standings.length
    assert_equal @member.name, standings.first.dig('user', 'name')
    assert_equal 1, standings.first['rank']
  end

  test "index counts an accepted submission of a registered participant" do
    Registration.create!(user: @member, contest: @contest)

    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal 1, body['problems'].first['solved']
    assert_equal 100, body['standings'].first.dig('result', 'score')
  end

  test "index ignores debug submissions" do
    Registration.create!(user: @member, contest: @contest)
    submissions(:member_submission).update_columns(output_capture: 'all')

    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal 0, body['problems'].first['solved']
    assert_equal({}, body['standings'].first['problems'].first)
  end

  # --- index: ジャッジ中の扱い ---

  JUDGE_TOKEN = '01HZX0000000000000000000AB'

  def first_problem_cell
    get api_contest_standings_url(contest_slug: @contest.slug)
    assert_response :success
    JSON.parse(response.body)['standings'].first['problems'].first
  end

  test "index treats a submission with a judge token as in progress even if its status is WA" do
    Registration.create!(user: @member, contest: @contest)
    submissions(:member_submission).update_columns(status: 'WA', point: 0, judge_token: JUDGE_TOKEN)

    # ジャッジ中の提出は集計しないので、ペナルティにならない
    assert_equal({}, first_problem_cell)
  end

  test "index counts a WA submission without a judge token as before" do
    Registration.create!(user: @member, contest: @contest)
    submissions(:member_submission).update_columns(status: 'WA', point: 0, judge_token: nil)

    assert_equal({ 'penalty' => 1 }, first_problem_cell)
  end

  test "index marks a submission with a judge token as in progress in ICPC mode" do
    @contest.update_columns(standings_mode: Contest.standings_modes[:icpc])
    Registration.create!(user: @member, contest: @contest)
    submissions(:member_submission).update_columns(status: 'WA', point: 0, judge_token: JUDGE_TOKEN)

    assert_equal({ 'is_in_progress' => true }, first_problem_cell)
  end

  test "index does not mark a finished submission as in progress in ICPC mode" do
    @contest.update_columns(standings_mode: Contest.standings_modes[:icpc])
    Registration.create!(user: @member, contest: @contest)
    submissions(:member_submission).update_columns(status: 'WA', point: 0, judge_token: nil)

    assert_equal({ 'penalty' => 1, 'is_in_progress' => false }, first_problem_cell)
  end

  # --- index: フラグ ---

  def standing_names(query)
    get "#{api_contest_standings_url(contest_slug: @contest.slug)}#{query}"
    assert_response :success
    JSON.parse(response.body)['standings'].map { |s| s.dig('user', 'name') }
  end

  test "index excludes open registrations with exclude_open=true" do
    Registration.create!(user: @member, contest: @contest, open_registration: true)
    assert_empty standing_names('?exclude_open=true')
  end

  test "index excludes open registrations with a valueless exclude_open" do
    Registration.create!(user: @member, contest: @contest, open_registration: true)
    assert_empty standing_names('?exclude_open')
  end

  test "index includes open registrations with exclude_open=false" do
    Registration.create!(user: @member, contest: @contest, open_registration: true)
    assert_equal [@member.name], standing_names('?exclude_open=false')
    assert_equal [@member.name], standing_names('?exclude_open=0')
  end

  test "index shows only teams with team_only=true" do
    Registration.create!(user: @member, contest: @contest)
    assert_empty standing_names('?team_only=true')
    assert_equal [@member.name], standing_names('?team_only=false')
  end

  test "index returns 404 for an unknown contest" do
    get api_contest_standings_url(contest_slug: 'no-such-contest')
    assert_response :not_found
  end

  # --- キャッシュ ---

  # ブロックの間に Standings::Builder が何回作られたか
  def count_builder_calls
    count = 0
    original = Standings::Builder.method(:new)
    Standings::Builder.define_singleton_method(:new) do |*args, **kwargs|
      count += 1
      original.call(*args, **kwargs)
    end
    yield
    count
  ensure
    Standings::Builder.define_singleton_method(:new, original)
  end

  def standings_body(query = '')
    get "#{api_contest_standings_url(contest_slug: @contest.slug)}#{query}"
    assert_response :success
    JSON.parse(response.body)
  end

  test "index does not build the standings again for the same conditions" do
    Registration.create!(user: @member, contest: @contest)

    calls = count_builder_calls do
      3.times { standings_body }
    end
    assert_equal 1, calls
  end

  test "index builds the standings separately for different flags" do
    Registration.create!(user: @member, contest: @contest)

    calls = count_builder_calls do
      standings_body
      standings_body('?exclude_open=true')
      standings_body('?team_only=true')
    end
    assert_equal 3, calls
  end

  test "index reflects a new submission and a new registration immediately" do
    Registration.create!(user: @member, contest: @contest)
    assert_equal 100, standings_body['standings'].first.dig('result', 'score')

    other = User.create!(name: 'other_user', email: 'other@example.com', password: 'password',
                         password_confirmation: 'password', provider: 'email', uid: 'other@example.com', role: 'member')
    Registration.create!(user: other, contest: @contest)
    assert_equal 2, standings_body['standings'].length

    Submission.create!(user: other, problem: @problem, path: '/submissions/new', status: 'AC', point: 100, lang: 'cpp')
    scores = standings_body['standings'].map { |row| row.dig('result', 'score') }
    assert_equal [100, 100], scores
  end

  test "index reflects a changed judge result immediately" do
    Registration.create!(user: @member, contest: @contest)
    assert_equal 100, standings_body['standings'].first.dig('result', 'score')

    submissions(:member_submission).update!(status: 'WA', point: 0)
    assert_equal 0, standings_body['standings'].first.dig('result', 'score')
  end

  test "index does not leak the problem name through the cache" do
    # 名前を見られる writer が先に読んでキャッシュに入れても、一般の利用者には名前を出さない
    sign_in_as @writer
    assert_equal @problem.name, standings_body['problems'].first['name']
    sign_out_user

    assert_nil standings_body['problems'].first['name']
  end

  test "index sorts by a problem column" do
    other = User.create!(name: 'other_user', email: 'other@example.com', password: 'password',
                         password_confirmation: 'password', provider: 'email', uid: 'other@example.com', role: 'member')
    Registration.create!(user: other, contest: @contest)
    Registration.create!(user: @member, contest: @contest)

    names = standings_body("?sort_column=#{@problem.position.downcase}&order=asc")['standings'].map { |r| r.dig('user', 'name') }
    assert_equal 'other_user', names.first

    names = standings_body("?sort_column=#{@problem.position.downcase}&order=desc")['standings'].map { |r| r.dig('user', 'name') }
    assert_equal @member.name, names.first
  end

  def freeze_with_late_submission
    @contest.update_columns(end_at: 1.hour.from_now, freeze_minutes: 90)
    time = 10.minutes.ago
    submissions(:member_submission).update_columns(created_at: time, updated_at: time)
    Registration.create!(user: @member, contest: @contest)
  end

  def standings_json(**params)
    get api_contest_standings_url(contest_slug: @contest.slug, **params)
    assert_response :success
    JSON.parse(response.body)
  end

  test "index shows the frozen view to users and anonymous during the freeze" do
    freeze_with_late_submission

    body = standings_json
    assert body['frozen']
    assert_equal 0, body['standings'].first.dig('result', 'score')
    assert_equal 1, body['standings'].first['problems'].first['frozen_count']

    sign_in_as @member
    body = standings_json
    assert body['frozen']
    assert_equal 0, body['standings'].first.dig('result', 'score')
  end

  test "index shows the unfrozen standings to the writer and the admin" do
    freeze_with_late_submission

    [@writer, @admin].each do |user|
      sign_in_as user
      body = standings_json
      assert_not body['frozen']
      assert_equal 100, body['standings'].first.dig('result', 'score')
    end
  end

  test "index shows the frozen view to the admin with frozen_view" do
    freeze_with_late_submission
    sign_in_as @admin

    body = standings_json(frozen_view: true)
    assert body['frozen']
    assert_equal 0, body['standings'].first.dig('result', 'score')
  end

  test "index ignores frozen_view when the standings are not frozen" do
    @contest.update_columns(freeze_minutes: nil)
    Registration.create!(user: @member, contest: @contest)

    body = standings_json(frozen_view: true)
    assert_not body['frozen']
    assert_equal 100, body['standings'].first.dig('result', 'score')
  end

  test "index shows everything after the freeze is released" do
    freeze_with_late_submission
    @contest.update_columns(unfreeze_at: Time.current)

    body = standings_json
    assert_not body['frozen']
    assert_equal 100, body['standings'].first.dig('result', 'score')
  end
end
