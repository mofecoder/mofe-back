# frozen_string_literal: true

require 'test_helper'

class Api::ContestsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
    @active_contest = contests(:active_contest)
    @ended_contest = contests(:ended_contest)
    @writer_problem = problems(:writer_problem)
    @standalone_problem = problems(:standalone_problem)
  end

  # --- index ---

  test "index returns 200 for anonymous users" do
    get api_contests_url
    assert_response :success

    body = JSON.parse(response.body)
    assert_kind_of Array, body['in_progress']
    assert_kind_of Array, body['future']
    assert_kind_of Array, body['past']
    assert_kind_of Array, body['permanent']
  end

  test "index classifies contests by period" do
    get api_contests_url
    assert_response :success

    body = JSON.parse(response.body)
    assert_includes body['in_progress'].map { |c| c['slug'] }, @active_contest.slug
    assert_includes body['past'].map { |c| c['slug'] }, @ended_contest.slug
  end

  test "index hides private contests from anonymous users" do
    @active_contest.update!(kind: 'private')

    get api_contests_url
    assert_response :success
    assert_not_includes JSON.parse(response.body)['in_progress'].map { |c| c['slug'] }, @active_contest.slug
  end

  test "index shows private contests that the user writes, tests or administers" do
    @active_contest.update!(kind: 'private')
    @ended_contest.update!(kind: 'private')
    sign_in_as @writer
    get api_contests_url
    assert_response :success
    body = JSON.parse(response.body)
    assert_includes body['in_progress'].pluck('slug'), @active_contest.slug
    assert_not_includes body['past'].pluck('slug'), @ended_contest.slug

    @member.contest_admins.create!(contest: @ended_contest)
    tester = @member.tester_relations.create!(problem: @writer_problem, approved: false)
    sign_in_as @member
    get api_contests_url
    assert_response :success
    body = JSON.parse(response.body)
    assert_not_includes body['in_progress'].pluck('slug'), @active_contest.slug
    assert_includes body['past'].pluck('slug'), @ended_contest.slug

    tester.update!(approved: true)
    get api_contests_url
    assert_response :success
    assert_includes JSON.parse(response.body)['in_progress'].pluck('slug'), @active_contest.slug

    tester.discard!
    get api_contests_url
    assert_response :success
    assert_not_includes JSON.parse(response.body)['in_progress'].pluck('slug'), @active_contest.slug
  end

  test "index shows private contests to admins" do
    @active_contest.update!(kind: 'private')

    sign_in_as @admin
    get api_contests_url
    assert_response :success
    assert_includes JSON.parse(response.body)['in_progress'].map { |c| c['slug'] }, @active_contest.slug
  end

  # --- show ---

  test "show returns 200 for anonymous users" do
    get api_contest_url(@active_contest)
    assert_response :success
    assert_equal @active_contest.slug, JSON.parse(response.body)['slug']
  end

  test "show hides tasks of a running contest from anonymous users" do
    get api_contest_url(@active_contest)
    assert_response :success
    assert_nil JSON.parse(response.body)['tasks']
  end

  test "show exposes tasks of an ended contest" do
    get api_contest_url(@ended_contest)
    assert_response :success
    assert_kind_of Array, JSON.parse(response.body)['tasks']
  end

  test "show reports whether the editorials exist once they are public" do
    get api_contest_url(@ended_contest)
    assert_not JSON.parse(response.body)['has_editorials']

    problems(:admin_problem).update_columns(editorial: '解説')
    get api_contest_url(@ended_contest)
    assert JSON.parse(response.body)['has_editorials']
  end

  test "show does not report editorials of a running contest" do
    problems(:writer_problem).update_columns(editorial: '解説')
    get api_contest_url(@active_contest)
    assert_not JSON.parse(response.body)['has_editorials']
  end

  test "show returns 404 for an unknown slug" do
    get api_contest_url(slug: 'no-such-contest')
    assert_response :not_found
  end

  # --- create ---

  test "create returns 401 when not authenticated" do
    post api_contests_url, params: { contest: { name: 'New', slug: 'new-contest' } }
    assert_response :unauthorized
  end

  test "create returns 403 for a member" do
    sign_in_as @member
    post api_contests_url, params: { contest: { name: 'New', slug: 'new-contest' } }
    assert_response :forbidden
  end

  test "create returns 403 for a writer" do
    sign_in_as @writer
    post api_contests_url, params: { contest: { name: 'New', slug: 'new-contest' } }
    assert_response :forbidden
  end

  test "create succeeds for an admin" do
    sign_in_as @admin
    assert_difference -> { Contest.count }, 1 do
      post api_contests_url, params: { contest: { name: 'New Contest', slug: 'new-contest', kind: 'normal', start_at: 1.day.from_now, end_at: 2.days.from_now } }
    end
    assert_response :created
  end

  test "create returns 422 when the contest is invalid" do
    sign_in_as @admin
    assert_no_difference -> { Contest.count } do
      post api_contests_url, params: { contest: { name: 'No Dates', slug: 'no-dates', kind: 'normal' } }
    end
    assert_response :unprocessable_content
    assert JSON.parse(response.body)['details'].key?('start_at')
  end

  # --- update ---

  test "update returns 401 when not authenticated" do
    patch api_contest_url(@active_contest), params: { contest: { name: 'Renamed' } }
    assert_response :unauthorized
  end

  test "update returns 403 for a member" do
    sign_in_as @member
    patch api_contest_url(@active_contest), params: { contest: { name: 'Renamed' } }
    assert_response :forbidden
  end

  test "update returns 403 for a writer who is not a contest admin" do
    sign_in_as @writer
    patch api_contest_url(@active_contest), params: { contest: { name: 'Renamed' } }
    assert_response :forbidden
  end

  test "update succeeds for an admin" do
    sign_in_as @admin
    patch api_contest_url(@active_contest), params: { contest: { name: 'Renamed' } }
    assert_response :no_content
    assert_equal 'Renamed', @active_contest.reload.name
  end

  test "update succeeds for a contest admin" do
    ContestAdmin.create!(contest: @active_contest, user: @writer)

    sign_in_as @writer
    patch api_contest_url(@active_contest), params: { contest: { name: 'Renamed' } }
    assert_response :no_content
  end

  # --- set_task ---

  test "set_task returns 401 when not authenticated" do
    put set_task_api_contest_url(@ended_contest), params: { problem_id: @standalone_problem.id }
    assert_response :unauthorized
  end

  test "set_task returns 400 when problem_id is missing" do
    sign_in_as @admin
    put set_task_api_contest_url(@ended_contest), params: { problem_slug: 'x', position: 'Z' }
    assert_response :bad_request
  end

  test "set_task returns 400 when problem_slug is missing" do
    sign_in_as @admin
    put set_task_api_contest_url(@ended_contest), params: { problem_id: @standalone_problem.id, position: 'Z' }
    assert_response :bad_request
  end

  test "set_task returns 400 when position is missing" do
    sign_in_as @admin
    put set_task_api_contest_url(@ended_contest), params: { problem_id: @standalone_problem.id, problem_slug: 'x' }
    assert_response :bad_request
  end

  test "set_task returns 409 when the problem already belongs to a contest" do
    sign_in_as @admin
    put set_task_api_contest_url(@ended_contest),
        params: { problem_id: @writer_problem.id, problem_slug: 'moved', position: 'Z' }
    assert_response :conflict
  end

  test "set_task assigns the problem to the contest for an admin" do
    sign_in_as @admin
    put set_task_api_contest_url(@ended_contest),
        params: { problem_id: @standalone_problem.id, problem_slug: 'assigned-problem', position: 'Z' }
    assert_response :no_content

    @standalone_problem.reload
    assert_equal @ended_contest.id, @standalone_problem.contest_id
    assert_equal 'assigned-problem', @standalone_problem.slug
    assert_equal 'Z', @standalone_problem.position
  end

  test "set_task returns 403 for a member" do
    member_problem = Problem.create!(
      name: 'Member Unset Problem', difficulty: 'easy', statement: 's', constraints: 'c',
      input_format: 'i', output_format: 'o', writer_user: @member
    )

    sign_in_as @member
    put set_task_api_contest_url(@ended_contest),
        params: { problem_id: member_problem.id, problem_slug: 'member-problem', position: 'Z' }
    assert_response :forbidden

    assert_nil member_problem.reload.contest_id
  end

  test "set_task returns 403 for a writer who is not a contest admin even with their own problem" do
    sign_in_as @writer
    put set_task_api_contest_url(@ended_contest),
        params: { problem_id: @standalone_problem.id, problem_slug: 'own-problem', position: 'Z' }
    assert_response :forbidden

    @standalone_problem.reload
    assert_nil @standalone_problem.contest_id
    assert_equal 'standalone-problem', @standalone_problem.slug
  end

  test "set_task assigns the writer's own problem for a contest admin" do
    ContestAdmin.create!(contest: @ended_contest, user: @writer)

    sign_in_as @writer
    put set_task_api_contest_url(@ended_contest),
        params: { problem_id: @standalone_problem.id, problem_slug: 'own-problem', position: 'Z' }
    assert_response :no_content

    assert_equal @ended_contest.id, @standalone_problem.reload.contest_id
  end

  test "set_task rejects a contest admin writer adding another user's problem" do
    other_problem = Problem.create!(
      name: 'Admin Unset Problem', difficulty: 'easy', statement: 's', constraints: 'c',
      input_format: 'i', output_format: 'o', writer_user: @admin
    )
    ContestAdmin.create!(contest: @ended_contest, user: @writer)

    sign_in_as @writer
    put set_task_api_contest_url(@ended_contest),
        params: { problem_id: other_problem.id, problem_slug: 'stolen-problem', position: 'Z' }
    assert_response :forbidden

    other_problem.reload
    assert_nil other_problem.contest_id
    assert_nil other_problem.slug
  end

  # --- rejudge ---

  test "rejudge returns 401 when not authenticated" do
    post api_contest_rejudge_url(contest_slug: @active_contest.slug),
         params: { submission_ids: [submissions(:member_submission).id] }
    assert_response :unauthorized
  end

  test "rejudge returns 403 for a member" do
    sign_in_as @member
    post api_contest_rejudge_url(contest_slug: @active_contest.slug),
         params: { submission_ids: [submissions(:member_submission).id] }
    assert_response :forbidden
  end

  test "rejudge resets the submission for an admin" do
    submission = submissions(:member_submission)

    sign_in_as @admin
    post api_contest_rejudge_url(contest_slug: @active_contest.slug),
         params: { submission_ids: [submission.id] }
    assert_response :no_content

    submission.reload
    assert_equal 'WR', submission.status
    assert_nil submission.point
  end

  def create_rejudge_submission(problem, status: 'AC', lang: 'cpp')
    submission = Submission.create!(
      user: @member, problem: problem, path: '/submissions/rejudge', status: status,
      point: 100, execution_time: 10, execution_memory: 10, lang: lang, public: true
    )
    TestcaseResult.create!(
      submission: submission, testcase: testcases(:one), status: 'AC', score: 100,
      execution_time: 10, execution_memory: 10
    )
    submission
  end

  test "rejudge resets every submission and removes testcase results" do
    submissions = Array.new(3) { create_rejudge_submission(@writer_problem) }
    ids = submissions.map(&:id)

    sign_in_as @admin
    post api_contest_rejudge_url(contest_slug: @active_contest.slug), params: { submission_ids: ids }
    assert_response :no_content

    submissions.each do |submission|
      submission.reload
      assert_equal 'WR', submission.status
      assert_nil submission.point
      assert_nil submission.execution_time
      assert_nil submission.execution_memory
    end
    assert_equal 0, TestcaseResult.where(submission_id: ids).count
  end

  test "rejudge clears the judge token and lease so the worker's later writes are ignored" do
    submission = create_rejudge_submission(@writer_problem, status: 'WA')
    submission.update_columns(
      judge_token: '01HZX0000000000000000000AB', judge_worker: 'judge-1', lease_until: 1.minute.from_now,
      judge_attempts: 2
    )

    sign_in_as @admin
    post api_contest_rejudge_url(contest_slug: @active_contest.slug), params: { submission_ids: [submission.id] }
    assert_response :no_content

    submission.reload
    assert_equal 'WR', submission.status
    assert_nil submission.judge_token
    assert_nil submission.lease_until
    assert_equal 0, submission.judge_attempts
    # どのサーバでジャッジしたかは残す
    assert_equal 'judge-1', submission.judge_worker
  end

  test "rejudge returns 403 and changes nothing when a submission of another contest is included" do
    own = create_rejudge_submission(@writer_problem)
    foreign = create_rejudge_submission(problems(:admin_problem))

    sign_in_as @admin
    post api_contest_rejudge_url(contest_slug: @active_contest.slug),
         params: { submission_ids: [own.id, foreign.id] }
    assert_response :forbidden
    assert_equal({ 'error' => 'このコンテストの提出ではないものが含まれています。' }, response.parsed_body)

    assert_equal 'AC', own.reload.status
    assert_equal 'AC', foreign.reload.status
    assert_equal 2, TestcaseResult.where(submission_id: [own.id, foreign.id]).count
  end

  test "rejudge returns 403 and changes nothing when a submission without permission is included" do
    TesterRelation.create!(problem: @writer_problem, user: @member, approved: true)
    other_problem = Problem.create!(
      slug: 'other-problem', name: 'Other', position: 'C', difficulty: 'Milk', statement: 's',
      constraints: 'c', input_format: 'i', output_format: 'o', writer_user_id: @admin.id,
      contest_id: @active_contest.id
    )
    permitted = create_rejudge_submission(@writer_problem)
    denied = create_rejudge_submission(other_problem)

    sign_in_as @member
    post api_contest_rejudge_url(contest_slug: @active_contest.slug),
         params: { submission_ids: [permitted.id, denied.id] }
    assert_response :forbidden
    assert_equal({ 'error' => "提出 #{denied.id} に対する権限がありません。" }, response.parsed_body)

    assert_equal 'AC', permitted.reload.status
    assert_equal 'AC', denied.reload.status
  end

  test "rejudge issues a constant number of queries regardless of the number of submissions" do
    count_queries = lambda do |ids|
      queries = 0
      counter = lambda do |_name, _start, _finish, _id, payload|
        queries += 1 unless %w[SCHEMA TRANSACTION].include?(payload[:name]) || payload[:cached]
      end
      ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
        post api_contest_rejudge_url(contest_slug: @active_contest.slug), params: { submission_ids: ids }
      end
      assert_response :no_content
      queries
    end

    sign_in_as @writer
    two = Array.new(2) { create_rejudge_submission(@writer_problem) }.map(&:id)
    five = Array.new(5) { create_rejudge_submission(@writer_problem) }.map(&:id)

    assert_equal count_queries.call(two), count_queries.call(five)
  end

  # --- インタラクティブ問題 ---

  test "rejudge returns 422 and changes nothing when a legacy submission to an interactive problem is included" do
    @writer_problem.update_columns(judge_type: 'interactive', interactor_path: 'interactor_sources/x')
    current = create_rejudge_submission(@writer_problem, lang: 'cpp23')
    legacy = create_rejudge_submission(@writer_problem, lang: 'cpp23_gcc:12.2.0')

    sign_in_as @admin
    with_judge_languages('both') do
      post api_contest_rejudge_url(contest_slug: @active_contest.slug), params: { submission_ids: [current.id, legacy.id] }
    end
    assert_response :unprocessable_content
    assert_equal(
      { 'error' => '旧ジャッジの言語の提出はインタラクティブ問題としてリジャッジできません。' }, response.parsed_body
    )
    assert_equal 'AC', current.reload.status
    assert_equal 'AC', legacy.reload.status
    assert_equal 2, TestcaseResult.where(submission_id: [current.id, legacy.id]).count
  end

  test "rejudge returns 422 and changes nothing when an interactive problem has no interactor" do
    @writer_problem.update_columns(judge_type: 'interactive', interactor_path: nil)
    submission = create_rejudge_submission(@writer_problem, lang: 'cpp23')

    sign_in_as @admin
    with_judge_languages('both') do
      assert_no_difference -> { TestcaseResult.where(submission_id: submission.id).count } do
        post api_contest_rejudge_url(contest_slug: @active_contest.slug), params: { submission_ids: [submission.id] }
      end
    end
    assert_response :unprocessable_content
    assert_equal 'interactor が設定されていない問題の提出はリジャッジできません。', response.parsed_body['error']
    assert_equal 'AC', submission.reload.status
  end

  test "rejudge resets submissions to an interactive problem in a new language" do
    @writer_problem.update_columns(judge_type: 'interactive', interactor_path: 'interactor_sources/x')
    submission = create_rejudge_submission(@writer_problem, lang: 'cpp23')

    sign_in_as @admin
    with_judge_languages('both') do
      post api_contest_rejudge_url(contest_slug: @active_contest.slug), params: { submission_ids: [submission.id] }
    end
    assert_response :no_content
    assert_equal 'WR', submission.reload.status
  end

  test "rejudge returns 404 for an unknown contest" do
    sign_in_as @admin
    post api_contest_rejudge_url(contest_slug: 'no-such-contest'), params: { submission_ids: [] }
    assert_response :not_found
  end
end
