# frozen_string_literal: true

require 'test_helper'

# NOTE: create の成功パスは Google Cloud Storage へソースをアップロードするためテストしない。
# 権限エラーで早期リターンする経路は GCS に到達しないので検証できる。
class Api::SubmissionsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
    @contest = contests(:active_contest)
    @ended_contest = contests(:ended_contest)
    @problem = problems(:writer_problem)
    @member_submission = submissions(:member_submission)
    @writer_submission = submissions(:writer_submission)
  end

  # --- index ---

  test "index returns 401 when not authenticated" do
    get api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :unauthorized
  end

  test "index returns only the current user's submissions" do
    sign_in_as @member
    get api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :success

    ids = JSON.parse(response.body)['data'].map { |s| s['id'] }
    assert_includes ids, @member_submission.id
    assert_not_includes ids, @writer_submission.id
  end

  test "index returns pagination metadata" do
    sign_in_as @member
    get api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :success

    pagination = JSON.parse(response.body).dig('meta', 'pagination')
    assert_equal 1, pagination['current']
    assert_nil pagination['previous']
    assert_equal 1, pagination['count']
    assert_equal 1, pagination['pages']
  end

  test "index filters the current user's submissions by a single language group" do
    python = create_submission(@member, @problem, lang: 'python')
    create_submission(@writer, @problem, lang: 'pypy3')

    sign_in_as @member
    get api_contest_submissions_url(contest_slug: @contest.slug), params: { lang_group: 'python' }
    assert_response :success
    assert_equal [python.id], JSON.parse(response.body)['data'].map { |submission| submission['id'] }
  end

  test "index returns 404 for an unknown contest" do
    sign_in_as @member
    get api_contest_submissions_url(contest_slug: 'no-such-contest')
    assert_response :not_found
  end

  # --- all ---

  test "all returns 403 for anonymous users while the contest is running" do
    get all_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :forbidden
  end

  test "all returns 200 for anonymous users once the contest has ended" do
    get all_api_contest_submissions_url(contest_slug: @ended_contest.slug)
    assert_response :success
    assert_kind_of Array, JSON.parse(response.body)['data']
  end

  test "all returns 403 for a member while the contest is running" do
    sign_in_as @member
    get all_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :forbidden
  end

  test "all returns the submissions of the problem writer" do
    sign_in_as @writer
    get all_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :success

    ids = JSON.parse(response.body)['data'].map { |s| s['id'] }
    assert_includes ids, @writer_submission.id
  end

  test "all returns every submission for an admin" do
    sign_in_as @admin
    get all_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :success

    ids = JSON.parse(response.body)['data'].map { |s| s['id'] }
    assert_includes ids, @member_submission.id
    assert_includes ids, @writer_submission.id
  end

  # --- all: 絞り込み・ソート ---

  def all_submission_ids(params)
    sign_in_as @admin
    get all_api_contest_submissions_url(contest_slug: @contest.slug), params: params
    assert_response :success
    JSON.parse(response.body)['data'].map { |s| s['id'] }
  end

  test "all sorts by the new sort param in descending order" do
    assert_equal [@member_submission.id, @writer_submission.id], all_submission_ids(sort: '-score')
  end

  test "all sorts by the new sort param in ascending order" do
    assert_equal [@writer_submission.id, @member_submission.id], all_submission_ids(sort: 'score')
  end

  test "all accepts multiple sort keys including task" do
    assert_equal [@writer_submission.id, @member_submission.id], all_submission_ids(sort: 'task,-executionTime')
  end

  test "all ignores unknown sort targets" do
    ids = all_submission_ids(sort: '-unknown,score')
    assert_equal [@writer_submission.id, @member_submission.id], ids
  end

  test "all filters by status with the new format" do
    assert_equal [@member_submission.id], all_submission_ids(status: ['AC'])
  end

  test "all filters by user name with the new format" do
    assert_equal [@writer_submission.id], all_submission_ids(user: @writer.name)
  end

  test "all filters by task slug with the new format" do
    assert_equal 2, all_submission_ids(task: [@problem.slug]).length
    assert_empty all_submission_ids(task: ['no-such-problem'])
  end

  test "all filters Python and PyPy keys and aliases as one group" do
    expected = %w[python pypy3 python:3.12.4 pypy310:7.3.16].map do |lang|
      create_submission(@member, @problem, lang: lang).id
    end
    create_submission(@member, @problem, lang: 'cpp23')

    assert_equal expected.sort, all_submission_ids(lang_group: ['python']).sort
  end

  test "all accepts multiple language groups" do
    python = create_submission(@member, @problem, lang: 'python')
    cpp = create_submission(@member, @problem, lang: 'cpp23')

    assert_equal [python.id, cpp.id].sort, all_submission_ids(lang_group: %w[python cpp]).sort
  end

  test "all returns no submissions for an unknown language group" do
    assert_empty all_submission_ids(lang_group: ['unknown'])
  end

  test "all combines task and language group filters" do
    python = create_submission(@member, @problem, lang: 'python')

    assert_equal [python.id], all_submission_ids(task: [@problem.slug], lang_group: ['python'])
    assert_empty all_submission_ids(task: ['no-such-problem'], lang_group: ['python'])
  end

  test "all filters language groups in the legacy options param" do
    pypy = create_submission(@member, @problem, lang: 'pypy310:7.3.16')
    options = { filter: [{ target: 'lang_group', value: ['python'] }] }.to_json

    assert_equal [pypy.id], all_submission_ids(options: options)
  end

  test "all still accepts the legacy options param" do
    options = {
      sort: [{ target: 'score', desc: false }],
      filter: [{ target: 'status', value: %w[AC WA] }]
    }.to_json
    assert_equal [@writer_submission.id, @member_submission.id], all_submission_ids(options: options)
  end

  test "all ignores unknown sort targets in the legacy options param" do
    options = { sort: [{ target: 'unknown', desc: true }] }.to_json
    assert_equal 2, all_submission_ids(options: options).length
  end

  # --- show ---
  #
  # 成功パスは SubmissionDetailSerializer#source が Google Cloud Storage を参照するため
  # テストしない。権限チェックで早期リターンするケースのみを検証する。

  test "show returns 403 for anonymous users while the contest is running" do
    get api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)
    assert_response :forbidden
  end

  test "show returns 403 for a member looking at another user's private submission" do
    sign_in_as @member
    get api_contest_submission_url(contest_slug: @contest.slug, id: @writer_submission.id)
    assert_response :forbidden
  end

  test "show returns 404 when the contest slug does not match the submission" do
    get api_contest_submission_url(contest_slug: @ended_contest.slug, id: @member_submission.id)
    assert_response :not_found
  end

  test "show returns 404 when the problem has no contest" do
    @member_submission.problem.update_columns(contest_id: nil)
    sign_in_as @member

    get api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)

    assert_response :not_found
  end

  test "show returns 404 when the problem is discarded" do
    @member_submission.problem.discard!
    sign_in_as @member

    get api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)

    assert_response :not_found
  end

  test "show returns 404 for an unknown submission" do
    get api_contest_submission_url(contest_slug: @contest.slug, id: 0)
    assert_response :not_found
  end

  # 開催中のコンテストでも、他人が書いた問題の contest_admin にはテストケース評価情報が見える
  test "show returns testcase results, names and score to a writer-role contest admin during the contest" do
    contest_admin = users(:writer_user)
    problem = problems(:admin_problem)
    problem.update_columns(contest_id: @contest.id)
    submission = Submission.create!(
      user: @member, problem: problem, path: '/submissions/ca',
      status: 'AC', point: 100, lang: 'cpp', public: false
    )
    submission.update_columns(updated_at: 1.minute.from_now)
    TestcaseResult.create!(
      submission: submission, testcase: testcases(:two),
      status: 'AC', score: 100, execution_time: 10, execution_memory: 10
    )
    ContestAdmin.create!(user: contest_admin, contest: @contest)
    assert_not_equal contest_admin.id, problem.writer_user_id

    sign_in_as contest_admin
    # source は GCS から取得されるのでスタブする
    client = Utils::GoogleCloudStorageClient
    original = client.method(:get_source)
    client.define_singleton_method(:get_source) { |_path| StringIO.new('int main(){}') }
    begin
      get api_contest_submission_url(contest_slug: @contest.slug, id: submission.id)
    ensure
      client.define_singleton_method(:get_source, original)
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal 1, body['testcase_results'].length
    assert_equal 'testcase_2', body['testcase_results'][0]['testcase_name']
    assert_equal 100, body['testcase_results'][0]['score']
    assert_equal ['testcase_2'], body['testcase_sets'][0]['testcases']
  end

  # --- toggle_published ---

  test "toggle_published returns 403 when not authenticated" do
    patch toggle_published_api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)
    assert_response :forbidden
  end

  test "toggle_published returns 403 for a member" do
    sign_in_as @member
    patch toggle_published_api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)
    assert_response :forbidden
  end

  test "toggle_published flips the flag for the problem writer" do
    sign_in_as @writer
    patch toggle_published_api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)
    assert_response :success

    assert_equal false, JSON.parse(response.body)['public']
    assert_equal false, @member_submission.reload.public
  end

  test "toggle_published flips the flag for an admin" do
    sign_in_as @admin
    patch toggle_published_api_contest_submission_url(contest_slug: @contest.slug, id: @writer_submission.id)
    assert_response :success

    assert_equal true, JSON.parse(response.body)['public']
    assert_equal true, @writer_submission.reload.public
  end

  # --- create ---

  test "create returns 401 when not authenticated" do
    post api_contest_task_submit_url(contest_slug: @contest.slug, task_slug: @problem.slug),
         params: { lang: 'cpp23' }
    assert_response :unauthorized
  end

  test "create returns 403 and creates no submission for an unauthorized user" do
    # member_user は直前の提出があり check_submit_limit で 425 になるため、
    # 提出履歴の無いユーザを作って権限チェックだけを検証する
    user = User.create!(
      name: 'nosubmit', email: 'nosubmit@example.com',
      password: 'password', password_confirmation: 'password',
      provider: 'email', uid: 'nosubmit@example.com', role: 'member'
    )
    # 開催中のコンテストに未登録なので Problem#has_permission? が false になる
    assert_not @problem.has_permission?(user)

    sign_in_as user
    assert_no_difference -> { Submission.count } do
      post api_contest_task_submit_url(contest_slug: @contest.slug, task_slug: @problem.slug),
           params: { lang: 'cpp23' }
    end
    assert_response :forbidden
  end

  def create_user(name)
    User.create!(
      name: name, email: "#{name}@example.com",
      password: 'password', password_confirmation: 'password',
      provider: 'email', uid: "#{name}@example.com", role: 'member'
    )
  end

  def create_team(contest, *users)
    team = TeamRegistration.create!(contest: contest, name: "team_#{SecureRandom.hex(3)}", passphrase: 'pass')
    users.each { |u| team.team_registration_users.create!(user: u) }
    team
  end

  def create_submission(user, problem, public: false, lang: 'cpp')
    Submission.create!(
      user: user, problem: problem, path: '/submissions/x',
      status: 'AC', point: 100, lang: lang, public: public
    )
  end

  # --- team ---

  test "team returns 401 when not authenticated" do
    get team_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :unauthorized
  end

  test "team returns 403 when the user is not in a team" do
    sign_in_as @member
    get team_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :forbidden
  end

  test "team returns submissions of all teammates only" do
    mate = create_user('mate')
    outsider = create_user('outsider')
    other_mate = create_user('other_mate')
    create_team(@contest, @member, mate)
    create_team(@contest, outsider, other_mate)
    mate_sub = create_submission(mate, @problem)
    outsider_sub = create_submission(outsider, @problem)
    other_contest_sub = create_submission(mate, problems(:admin_problem))

    sign_in_as @member
    get team_api_contest_submissions_url(contest_slug: @contest.slug)
    assert_response :success

    data = JSON.parse(response.body)['data']
    ids = data.map { |s| s['id'] }
    assert_includes ids, @member_submission.id
    assert_includes ids, mate_sub.id
    assert_not_includes ids, outsider_sub.id
    assert_not_includes ids, other_contest_sub.id
    assert_not_includes ids, @writer_submission.id
    assert_includes data.map { |s| s.dig('user', 'name') }, 'mate'
  end

  test "team paginates" do
    mate = create_user('mate')
    create_team(@contest, @member, mate)
    create_submission(mate, @problem)

    sign_in_as @member
    get team_api_contest_submissions_url(contest_slug: @contest.slug), params: { count: 1, page: 2 }
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal 1, body['data'].length
    pagination = body.dig('meta', 'pagination')
    assert_equal 2, pagination['current']
    assert_equal 2, pagination['pages']
  end

  test "team accepts the sort and filter query params" do
    mate = create_user('mate')
    create_team(@contest, @member, mate)
    create_submission(mate, @problem)

    sign_in_as @member
    get team_api_contest_submissions_url(contest_slug: @contest.slug), params: { user: 'mate', sort: '-date' }
    assert_response :success

    names = JSON.parse(response.body)['data'].map { |s| s.dig('user', 'name') }
    assert_equal ['mate'], names
  end

  test "team filters teammates' submissions by language group" do
    mate = create_user('mate')
    create_team(@contest, @member, mate)
    python = create_submission(mate, @problem, lang: 'python:3.12.4')
    create_submission(mate, @problem, lang: 'cpp23')
    create_submission(@writer, @problem, lang: 'pypy3')

    sign_in_as @member
    get team_api_contest_submissions_url(contest_slug: @contest.slug), params: { lang_group: ['python'] }
    assert_response :success
    assert_equal [python.id], JSON.parse(response.body)['data'].map { |submission| submission['id'] }
  end

  # --- show (teammate) ---

  test "show returns 200 for a teammate's private submission" do
    mate = create_user('mate')
    create_team(@contest, @member, mate)
    sub = create_submission(mate, @problem)

    sign_in_as @member
    # GCS へ到達しないよう get_source を一時的に差し替える
    client = Utils::GoogleCloudStorageClient
    original = client.method(:get_source)
    client.define_singleton_method(:get_source) { |*| StringIO.new('int main() {}') }
    begin
      get api_contest_submission_url(contest_slug: @contest.slug, id: sub.id)
    ensure
      client.define_singleton_method(:get_source, original)
    end
    assert_response :success
  end

  test "show returns 403 for a private submission of a user in another team" do
    mate = create_user('mate')
    outsider = create_user('outsider')
    create_team(@contest, @member, mate)
    create_team(@contest, outsider)
    sub = create_submission(outsider, @problem)

    sign_in_as @member
    get api_contest_submission_url(contest_slug: @contest.slug, id: sub.id)
    assert_response :forbidden
  end

  # --- デバッグ提出 ---

  # Utils::GoogleCloudStorageClient の特異メソッドを一時的に差し替える
  def stub_gcs(name, impl)
    client = Utils::GoogleCloudStorageClient
    original = client.method(name)
    client.define_singleton_method(name, impl)
    yield
  ensure
    client.define_singleton_method(name, original)
  end

  def submit(problem, lang: 'cpp23', **query)
    post api_contest_task_submit_url(contest_slug: @contest.slug, task_slug: problem.slug, lang: lang, **query),
         params: 'int main(){}', headers: { 'CONTENT_TYPE' => 'text/plain' }
  end

  test "create marks a debug submission of the problem writer" do
    sign_in_as @writer
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('both') do
        assert_difference -> { Submission.count }, 2 do
          submit(@problem, debug: 1)
          assert_response :success
          submit(@problem)
          assert_response :success
        end
      end
    end
    debug, normal = Submission.order(id: :desc).limit(2).to_a.reverse
    assert_equal 'all', debug.output_capture
    assert_nil normal.output_capture
  end

  def post_source(source, problem: @problem, lang: 'cpp23')
    post api_contest_task_submit_url(contest_slug: @contest.slug, task_slug: problem.slug, lang: lang),
         params: source, headers: { 'CONTENT_TYPE' => 'text/plain' }
  end

  def participant(name = 'participant')
    user = create_user(name)
    Registration.create!(user: user, contest: @contest)
    user
  end

  test "create returns 413 and uploads nothing when the source is too large" do
    sign_in_as participant
    stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
      with_judge_languages('both') do
        assert_no_difference -> { Submission.count } do
          post_source('a' * (Limits::MAX_SOURCE_BYTES + 1))
        end
      end
    end
    assert_response :content_too_large
  end

  test "create accepts a source of exactly the maximum size" do
    sign_in_as participant
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('both') do
        assert_difference -> { Submission.count }, 1 do
          post_source('a' * Limits::MAX_SOURCE_BYTES)
        end
      end
    end
    assert_response :success
  end

  test "create returns 422 for an empty source" do
    sign_in_as participant
    stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
      with_judge_languages('both') do
        assert_no_difference -> { Submission.count } do
          post_source("  \n")
        end
      end
    end
    assert_response :unprocessable_content
  end

  test "create returns 422 for a source that is not valid UTF-8" do
    sign_in_as participant
    stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
      with_judge_languages('both') do
        assert_no_difference -> { Submission.count } do
          post_source("int main(){}\xff\xfe".b)
        end
      end
    end
    assert_response :unprocessable_content
  end

  test "create returns 425 on the second submission within the limit" do
    sign_in_as participant
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('both') do
        post_source('int main(){}')
        assert_response :success

        assert_no_difference -> { Submission.count } do
          post_source('int main(){}')
        end
      end
    end
    assert_response :too_early
    assert response.headers['Retry-After'].to_i.positive?
  end

  test "create returns 425 and removes the uploaded source when the limit is hit between the check and the save" do
    user = participant
    sign_in_as user
    deleted = []
    # 事前の確認の後、アップロードの間に同じユーザーの別のリクエストが提出を保存した状況を作る
    # (stub の lambda は特異メソッドとして実行されるので、self がテストではなくなる。テストを変数に取っておく)
    test = self
    problem = @problem
    upload = lambda do |*|
      test.create_submission(user, problem) unless Submission.where(user: user).exists?
    end

    stub_gcs(:upload_source, upload) do
      stub_gcs(:delete_source, ->(path) { deleted << path }) do
        with_judge_languages('both') do
          assert_difference -> { Submission.where(user: user).count }, 1 do
            post_source('int main(){}')
          end
        end
      end
    end
    assert_response :too_early
    assert_equal 1, deleted.length
    assert_match %r{\Asubmit_sources/}, deleted.first
  end

  test "create rejects a debug submission from a participant" do
    user = create_user('participant')
    Registration.create!(user: user, contest: @contest)
    assert @problem.has_permission?(user)

    sign_in_as user
    assert_no_difference -> { Submission.count } do
      submit(@problem, debug: 1)
    end
    assert_response :forbidden
  end

  # 提出できるのは active な項目の key だけ（alias と旧言語は受け付けない）。
  # 新旧のジャッジの並行運用では、MOFE_JUDGE_LANGUAGES で旧ジャッジの言語と新しい言語を選ぶ。
  [
    ['old', 'an unknown lang', 'cpp'],
    ['old', 'an inactive language', 'python:3.11.4'],
    ['old', 'a new language', 'cpp23'],
    ['old', 'an empty lang', ''],
    ['both', 'an unknown lang', 'cpp'],
    ['both', 'an inactive language', 'cpp17_gcc10'],
    ['new', 'an inactive language', 'python:3.11.4'],
    ['new', 'an alias of an active language', 'cpp23_gcc:12.2.0'],
    ['new', 'an empty lang', ''],
  ].each do |mode, desc, lang|
    test "create rejects #{desc} in #{mode}" do
      sign_in_as @writer
      stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
        with_judge_languages(mode) do
          assert_no_difference -> { Submission.count } do
            submit(@problem, lang: lang)
          end
        end
      end
      assert_response :unprocessable_content
      assert_equal 'この言語では提出できません。', JSON.parse(response.body)['error']
    end
  end

  [
    ['old', 'cpp23_gcc:12.2.0'],
    ['both', 'cpp23'],
    ['both', 'cpp23_gcc:12.2.0'],
    ['new', 'cpp23'],
  ].each do |mode, lang|
    test "create accepts #{lang} in #{mode}" do
      sign_in_as @writer
      stub_gcs(:upload_source, ->(*) {}) do
        with_judge_languages(mode) { submit(@problem, lang: lang) }
      end
      assert_response :success
      assert_equal lang, Submission.order(:id).last.lang
    end
  end

  # 旧ジャッジは出力を保存しないので、旧ジャッジの言語ではデバッグ提出できない
  %w[old both].each do |mode|
    test "create rejects a debug submission in a language of the legacy judge in #{mode}" do
      sign_in_as @writer
      stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
        with_judge_languages(mode) do
          assert_no_difference -> { Submission.count } do
            submit(@problem, lang: 'cpp23_gcc:12.2.0', debug: 1)
          end
        end
      end
      assert_response :unprocessable_content
      assert_equal '旧ジャッジの言語ではデバッグ提出できません。', JSON.parse(response.body)['error']
    end
  end

  test "create rejects a submission without lang" do
    sign_in_as @writer
    assert_no_difference -> { Submission.count } do
      post api_contest_task_submit_url(contest_slug: @contest.slug, task_slug: @problem.slug),
           params: 'int main(){}', headers: { 'CONTENT_TYPE' => 'text/plain' }
    end
    assert_response :unprocessable_content
  end

  test "create stores the key of an active language" do
    sign_in_as @writer
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('new') { submit(@problem, lang: 'python') }
    end
    assert_response :success
    assert_equal 'python', Submission.order(:id).last.lang
  end

  OUTPUTS_META = {
    prefix: '1/01JTOKEN/1/',
    streams: {
      user_stdout: { size: 4, saved: 4, truncated: false },
      user_stderr: { size: nil, saved: 1_048_576, truncated: true },
      checker_stderr: { size: nil, saved: nil, truncated: false, error: 'upload' },
    },
  }.to_json

  # member の提出（writer_problem、公開）をデバッグ提出にして、結果を1件付ける
  def debug_result(created_at: Time.current)
    @member_submission.update_columns(output_capture: 'all', updated_at: 1.minute.from_now)
    TestcaseResult.create!(
      submission: @member_submission, testcase: testcases(:one), status: 'WA', score: 0,
      execution_time: 1, execution_memory: 1, outputs: OUTPUTS_META, created_at: created_at
    )
  end

  test "show gives the outputs of a debug submission to the writer" do
    result = debug_result
    sign_in_as @writer
    stub_gcs(:get_source, ->(*) { StringIO.new('int main(){}') }) do
      get api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)
    end
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal true, body['debug']
    tr = body['testcase_results'].first
    assert_equal result.id, tr['id']
    assert_equal false, tr.dig('outputs', 'expired')
    assert_equal(
      [
        { 'stream' => 'user_stdout', 'size' => 4, 'saved' => 4, 'truncated' => false, 'error' => nil },
        { 'stream' => 'user_stderr', 'size' => nil, 'saved' => 1_048_576, 'truncated' => true, 'error' => nil },
        { 'stream' => 'checker_stderr', 'size' => nil, 'saved' => nil, 'truncated' => false, 'error' => 'upload' },
      ],
      tr.dig('outputs', 'streams')
    )
  end

  test "testcase results carry no outputs for people who cannot see them" do
    result = debug_result
    json = TestcaseResultSerializer.new(result, output_streams: []).as_json
    assert_not json.key?(:outputs)
    json = TestcaseResultSerializer.new(result, output_streams: %w[user_stdout]).as_json
    assert_equal %w[user_stdout], json[:outputs][:streams].map { |x| x[:stream] }
  end

  test "all marks debug submissions" do
    @member_submission.update_columns(output_capture: 'all')
    sign_in_as @admin
    get all_api_contest_submissions_url(contest_slug: @contest.slug)
    debug = JSON.parse(response.body)['data'].to_h { |s| [s['id'], s['debug']] }
    assert_equal({ @member_submission.id => true, @writer_submission.id => false }, debug)
  end

  def get_output(result, stream, **query)
    get output_api_contest_submission_url(
      contest_slug: @contest.slug, id: @member_submission.id, testcase_result_id: result.id, stream: stream, **query
    )
  end

  test "output returns the saved bytes to the writer" do
    result = debug_result
    sign_in_as @writer
    names = []
    stub_gcs(:get_judge_output, ->(name) { names << name; "c\xFFd\n".b }) do
      get_output(result, 'user_stdout')
      assert_response :success
      assert_equal "c\xFFd\n".b, response.body.b
      assert_match %r{\Atext/plain}, response.media_type
      assert_match(/\Ainline/, response.headers['Content-Disposition'])

      get_output(result, 'user_stderr', download: 1)
      assert_response :success
      assert_match(/\Aattachment/, response.headers['Content-Disposition'])
      assert_match(/#{@member_submission.id}_testcase_1_user_stderr\.txt/, response.headers['Content-Disposition'])
    end
    assert_equal ['1/01JTOKEN/1/user_stdout', '1/01JTOKEN/1/user_stderr'], names
  end

  test "output returns 403 to the submitter who is not a writer" do
    result = debug_result
    sign_in_as @member
    get_output(result, 'user_stdout')
    assert_response :forbidden
  end

  test "output returns 403 to anonymous users" do
    result = debug_result
    get_output(result, 'user_stdout')
    assert_response :forbidden
  end

  test "output returns 404 for unknown, unsaved or failed streams" do
    result = debug_result
    sign_in_as @writer
    get_output(result, 'secret')
    assert_response :not_found
    get_output(result, 'checker_stdout') # 保存していない
    assert_response :not_found
    get_output(result, 'checker_stderr') # 保存できなかった
    assert_response :not_found
    get output_api_contest_submission_url(
      contest_slug: @contest.slug, id: @member_submission.id, testcase_result_id: 0, stream: 'user_stdout'
    )
    assert_response :not_found
    get output_api_contest_submission_url(
      contest_slug: @ended_contest.slug, id: @member_submission.id, testcase_result_id: result.id, stream: 'user_stdout'
    )
    assert_response :not_found
  end

  test "output returns 410 after three days or when GCS no longer has it" do
    sign_in_as @writer
    stub_gcs(:get_judge_output, ->(*) { flunk 'GCS を見ない' }) do
      get_output(debug_result(created_at: 3.days.ago - 1.minute), 'user_stdout')
      assert_response :gone
    end
    stub_gcs(:get_judge_output, ->(*) { nil }) do
      get_output(debug_result, 'user_stdout')
      assert_response :gone
    end
  end

  # --- TLE ノックアウト ---

  %w[old both].each do |mode|
    test "create rejects TLE knockout in a language of the legacy judge in #{mode}" do
      sign_in_as @writer
      stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
        with_judge_languages(mode) do
          assert_no_difference -> { Submission.count } do
            submit(@problem, lang: 'cpp23_gcc:12.2.0', tle_knockout: 1)
          end
        end
      end
      assert_response :unprocessable_content
      assert_equal '旧ジャッジの言語では TLE ノックアウトを使えません。', JSON.parse(response.body)['error']
    end
  end

  # --- インタラクティブ問題 ---

  [{}, { debug: 1 }].each do |query|
    test "create rejects a submission to an interactive problem without an interactor #{query}" do
      @problem.update_columns(judge_type: 'interactive', interactor_path: nil)
      sign_in_as @writer
      stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
        with_judge_languages('new') do
          assert_no_difference -> { Submission.count } do
            submit(@problem, **query)
          end
        end
      end
      assert_response :unprocessable_content
      assert_equal 'この問題は interactor が設定されていません。', JSON.parse(response.body)['error']
    end

    test "create rejects a language of the legacy judge for an interactive problem #{query}" do
      @problem.update_columns(judge_type: 'interactive', interactor_path: 'interactor_sources/x')
      sign_in_as @writer
      stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }) do
        with_judge_languages('both') do
          assert_no_difference -> { Submission.count } do
            submit(@problem, lang: 'cpp23_gcc:12.2.0', **query)
          end
        end
      end
      assert_response :unprocessable_content
      # デバッグ提出は先にデバッグ提出の検査で断られる
      expected = query[:debug] ? '旧ジャッジの言語ではデバッグ提出できません。' : '旧ジャッジの言語ではインタラクティブ問題に提出できません。'
      assert_equal expected, JSON.parse(response.body)['error']
    end
  end

  test "create accepts a new language for an interactive problem with an interactor" do
    @problem.update_columns(judge_type: 'interactive', interactor_path: 'interactor_sources/x')
    sign_in_as @writer
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('both') do
        assert_difference -> { Submission.count }, 2 do
          submit(@problem, lang: 'cpp23')
          assert_response :success
          submit(@problem, lang: 'cpp23', debug: 1)
          assert_response :success
        end
      end
    end
  end

  test "create still accepts a language of the legacy judge for a batch problem" do
    assert_equal 'batch', @problem.judge_type
    sign_in_as @writer
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('both') { submit(@problem, lang: 'cpp23_gcc:12.2.0') }
    end
    assert_response :success
  end

  test "show and output handle the streams of the interactor" do
    @member_submission.update_columns(output_capture: 'all', updated_at: 1.minute.from_now)
    result = TestcaseResult.create!(
      submission: @member_submission, testcase: testcases(:one), status: 'AC', score: 0,
      execution_time: 1, execution_memory: 1,
      outputs: {
        prefix: '1/01JTOKEN/1/',
        streams: {
          interactor_stdout: { size: 3, saved: 3, truncated: false },
          interactor_stderr: { size: 0, saved: 0, truncated: false },
        },
      }.to_json
    )
    sign_in_as @writer
    stub_gcs(:get_source, ->(*) { StringIO.new('int main(){}') }) do
      get api_contest_submission_url(contest_slug: @contest.slug, id: @member_submission.id)
    end
    assert_response :success
    streams = JSON.parse(response.body)['testcase_results'].first.dig('outputs', 'streams').map { |x| x['stream'] }
    assert_equal %w[interactor_stdout interactor_stderr], streams

    names = []
    stub_gcs(:get_judge_output, ->(name) { names << name; "ok\n" }) do
      get_output(result, 'interactor_stdout')
    end
    assert_response :success
    assert_equal "ok\n", response.body
    assert_equal ['1/01JTOKEN/1/interactor_stdout'], names
  end

  # 提出して、作られた提出を返す
  def submit_and_fetch(problem, **query)
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('new') { submit(problem, **query) }
    end
    assert_response :success
    Submission.order(:id).last
  end

  test "create stores tle_knockout when the problem allows it" do
    sign_in_as @writer
    assert @problem.tle_knockout_enabled?
    assert_equal true, submit_and_fetch(@problem, tle_knockout: 1).tle_knockout
    assert_equal false, submit_and_fetch(@problem).tle_knockout
  end

  test "create silently drops tle_knockout when the problem does not allow it" do
    sign_in_as @writer
    set = @problem.testcase_sets.create!(name: 'partial', points: 50, is_sample: false, aggregate_type: :sum)
    assert_equal false, submit_and_fetch(@problem, tle_knockout: 1).tle_knockout

    set.discard!
    @problem.update!(tle_knockout: false)
    assert_equal false, submit_and_fetch(@problem, tle_knockout: 1).tle_knockout
  end

  test "create lets a participant choose TLE knockout" do
    user = create_user('knockout')
    Registration.create!(user: user, contest: @contest)
    sign_in_as user
    assert_equal true, submit_and_fetch(@problem, tle_knockout: 'true').tle_knockout
  end

  # member の提出（writer_problem）を、2 ケース中 1 件目で TLE になってノックアウトした提出にする
  def knockout_submission(judge_token: nil)
    extra = Testcase.create!(problem: @problem, name: 'testcase_9', input: '', output: '')
    testcase_sets(:one).testcases << extra
    @member_submission.update_columns(
      tle_knockout: true, status: 'TLE', point: 0, judge_token: judge_token, updated_at: 1.minute.from_now
    )
    TestcaseResult.create!(
      submission: @member_submission, testcase: testcases(:one), status: 'TLE', score: 0,
      execution_time: 2000, execution_memory: 1
    )
    @member_submission
  end

  def get_detail(submission, user)
    sign_in_as user
    stub_gcs(:get_source, ->(*) { StringIO.new('int main(){}') }) do
      get api_contest_submission_url(contest_slug: @contest.slug, id: submission.id)
    end
    assert_response :success
    JSON.parse(response.body)
  end

  test "show returns results and skipped testcases of a knocked-out submission" do
    body = get_detail(knockout_submission, @writer)
    assert_equal true, body['tle_knockout']
    assert_equal ['testcase_1'], body['testcase_results'].map { |r| r['testcase_name'] }
    assert_equal ['testcase_9'], body['skipped_testcases']
    set = body['testcase_sets'].find { |x| x['name'] == 'sample_set' }
    assert_equal({ 'TLE' => 1, 'SKIP' => 1 }, set['results'])
    assert_equal %w[testcase_1 testcase_9], set['testcases']
    assert_nil body['judge_status']
  end

  test "show awards zero points for an all set whose testcases were skipped" do
    submission = knockout_submission
    # worker の提出全体の status はテストケースの TLE と一致するとは限らない
    submission.update_columns(status: 'WA')
    skipped_set = @problem.testcase_sets.create!(
      name: 'skipped set', points: 100, aggregate_type: :all, is_sample: false
    )
    skipped_set.testcases << @problem.testcases.find_by!(name: 'testcase_9')

    body = get_detail(submission, @writer)
    set = body['testcase_sets'].find { |entry| entry['name'] == skipped_set.name }
    assert_equal({ 'SKIP' => 1 }, set['results'])
    assert_equal 0, set['point']
  end

  test "show does not report skipped testcases for a compile error with knockout enabled" do
    @member_submission.update_columns(tle_knockout: true, status: 'CE', judge_token: nil, updated_at: 1.minute.from_now)

    body = get_detail(@member_submission, @writer)
    assert_equal 'CE', body['status']
    assert_empty body['skipped_testcases']
    assert_nil body['testcase_sets']
  end

  test "show does not report skipped testcases for a finished submission without a TLE result" do
    submission = knockout_submission
    submission.update_columns(status: 'WA')
    submission.testcase_results.first.update!(status: 'WA')

    body = get_detail(submission, @writer)
    assert_empty body['skipped_testcases']
    assert_nil body['testcase_sets']
  end

  test "show hides testcase names of a knocked-out submission from participants during the contest" do
    Registration.create!(user: @member, contest: @contest)
    body = get_detail(knockout_submission, @member)
    assert_equal [], body['testcase_results']
    assert_equal [], body['skipped_testcases']
    set = body['testcase_sets'].find { |x| x['name'] == 'sample_set' }
    assert_equal({ 'TLE' => 1, 'SKIP' => 1 }, set['results'])
    assert_nil set['testcases']
  end

  test "show still hides results of a knockout submission under judging" do
    body = get_detail(knockout_submission(judge_token: '01JTOKEN'), @writer)
    assert_equal [], body['testcase_results']
    assert_nil body['testcase_sets']
    assert_equal [], body['skipped_testcases']
  end

  test "show returns no skipped testcases for a normal submission" do
    body = get_detail(@member_submission, @writer)
    assert_equal false, body['tle_knockout']
    assert_equal [], body['skipped_testcases']
  end

  test "all returns tle_knockout and no judge_status for a knocked-out submission" do
    knockout_submission
    sign_in_as @admin
    get all_api_contest_submissions_url(contest_slug: @contest.slug)
    data = JSON.parse(response.body)['data'].to_h { |s| [s['id'], s] }
    assert_equal true, data[@member_submission.id]['tle_knockout']
    assert_nil data[@member_submission.id]['judge_status']
    assert_equal false, data[@writer_submission.id]['tle_knockout']
  end
end
