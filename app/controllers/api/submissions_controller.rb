class Api::SubmissionsController < Api::ApplicationController
  include Pagination
  before_action :authenticate_user!, except: [:all, :show, :toggle_published, :output]

  def index
    if current_user.nil?
      render status: :unauthorized
      return
    end
    contest_slug = params[:contest_slug]
    contest = Contest.find_by!(slug: contest_slug)
    authorize [:api, contest], :submissions?

    render_user_submissions(contest, [current_user.id])
  end

  # 同じチームのメンバー全員（自分を含む）の提出
  def team
    contest = Contest.find_by!(slug: params[:contest_slug])
    authorize [:api, contest], :team_submissions?

    render_user_submissions(contest, contest.teammate_user_ids(current_user))
  end

  def all
    contest_slug = params[:contest_slug]
    # @type [Contest]
    contest = Contest.find_by!(slug: contest_slug)
    page = params[:page] || 1
    count = params[:count] || 20

    contest_policy = policy([:api, contest])
    including_problem_id = contest_policy.visible_submission_problem_ids

    # 可視の問題が 1 つも無ければ 403（authorize は同じポリシーインスタンスを再利用する）
    authorize [:api, contest], :all_submissions?

    permission = contest_policy.contest_admin?

    all_submissions = Submission
                        .includes(problem: :testcase_sets)
                        .preload(:testcase_results)
                        .eager_load(:user)
                        .joins(problem: :contest)
                        .where("contests.slug = ?", contest_slug)
                        .where(problem_id: including_problem_id)
                        .where("(submissions.public OR submissions.user_id = ? OR problems.writer_user_id = ? OR ?)",
                               user_signed_in? ? current_user.id : -1,
                               user_signed_in? ? current_user.id : -1,
                               permission)
                        .page(page)
                        .per(count)

    submissions(
      all_submissions,
      contest.problems.pluck(:id),
      params[:options]
    )
  end

  def show
    # 独自のエラーメッセージを返すため authorize ではなく policy() で判定する
    skip_authorization

    #@type [Submission]
    submission = Submission.includes(testcase_results: :testcase).find(params[:id])
    contest = submission.problem&.contest

    if contest.nil? || contest.slug != params[:contest_slug]
      render status: :not_found
      return
    end

    is_admin_or_writer = policy([:api, submission.problem]).admin_or_writer?

    unless policy([:api, submission]).show?
      render_api_error('この提出は非公開です', status: :forbidden)
      return
    end

    samples = submission
                  .problem
                  .testcase_sets
                  .where(is_sample: 1)
                  .joins(:testcases)
                  .pluck(:testcase_id)

    in_contest = contest.end_at.future? && !is_admin_or_writer
    r_count = submission.testcase_results.count
    testcases_at_submit = submission.problem.testcases
                            .where('created_at < ?', submission.updated_at)
    t_count = testcases_at_submit.count

    testcase_results_map = submission.testcase_results.map { |x| [x.testcase_id, x] }.to_h

    # TLE ノックアウトで終えた提出は結果の件数が足りなくても結果を見せ、飛ばしたケースを SKIP として数える
    knockout_finished = submission.tle_knockout_finished? && testcase_results_map.values.any? { |result| result.status == 'TLE' }
    hide_results = r_count < t_count && !knockout_finished
    skipped = if knockout_finished
                testcases_at_submit.where.not(id: testcase_results_map.keys).order(:name).to_a
              else
                []
              end
    skipped_ids = skipped.to_set(&:id)

    testcase_sets = submission.problem.testcase_sets.eager_load(:testcases).order('testcases.name')
    # @type [TestcaseSet] testcase_set
    testcase_set_results = hide_results ? nil : testcase_sets.map do |testcase_set|
      testcase_set_map(in_contest, testcase_results_map, testcase_set, skipped_ids)
    end

    render json: submission,
           admin: is_admin_or_writer,
           serializer: SubmissionDetailSerializer,
           in_contest: in_contest,
           hide_results: hide_results,
           tle_knockout_finished: knockout_finished,
           # コンテスト中の参加者にはテストケース名を見せない（件数はセットの results['SKIP'] に出る）
           skipped_testcases: in_contest ? [] : skipped.map(&:name),
           samples: in_contest ? Set.new(samples) : nil,
           result_count: r_count,
           testcase_count: t_count,
           testcase_sets: testcase_set_results,
           output_streams: policy([:api, submission]).output_streams,
           permission: submission.problem.check_admin_or_writer_or_tester(current_user)
  end

  # デバッグ提出の出力。text/plain でバイトのまま返す（?download=1 で attachment）。
  # 見られない → 403、未知のストリーム・保存していない → 404、期限切れ・GCS に無い → 410
  def output
    skip_authorization

    submission = Submission.find(params[:id])
    if submission.problem.contest&.slug != params[:contest_slug]
      render status: :not_found
      return
    end

    stream = params[:stream]
    unless TestcaseResult::OUTPUT_STREAMS.include?(stream)
      render_api_error('不明な出力です', status: :not_found)
      return
    end
    unless policy([:api, submission]).output_streams.include?(stream)
      render_api_error('この出力は見られません', status: :forbidden)
      return
    end

    result = submission.testcase_results_raw.find_by(id: params[:testcase_result_id])
    meta = result&.outputs_meta
    info = meta&.dig('streams', stream)
    if info.nil? || info['error'].present?
      render_api_error('この出力は保存されていません', status: :not_found)
      return
    end
    if result.outputs_expired?
      render_api_error('出力の保存期間（3日）を過ぎました', status: :gone)
      return
    end

    data = Utils::GoogleCloudStorageClient.get_judge_output("#{meta['prefix']}#{stream}")
    if data.nil?
      render_api_error('出力の保存期間（3日）を過ぎました', status: :gone)
      return
    end

    name = "#{submission.id}_#{result.testcase&.name || result.testcase_id}_#{stream}.txt"
    send_data data,
              type: 'text/plain; charset=utf-8',
              disposition: params[:download].present? ? 'attachment' : 'inline',
              filename: name
  end

  def create
    if current_user.nil?
      render status: :unauthorized
      return
    end

    problem = Problem.find_by!(slug: params[:task_slug])
    authorize [:api, problem], :submit?

    # デバッグ提出（各テストケースの出力を保存する）は問題を作る人だけ
    debug = ActiveModel::Type::Boolean.new.cast(params[:debug]) || false
    if debug && !policy([:api, problem]).admin_or_writer?
      render_api_error('デバッグ提出はできません', status: :forbidden)
      return
    end

    unless Language.submittable?(params[:lang])
      render_api_error('この言語では提出できません。', status: :unprocessable_content)
      return
    end

    check_submission_memory_limit!(problem, params[:lang])

    # 旧ジャッジは出力を保存しないので、旧ジャッジの言語ではデバッグ提出させない
    if debug && Language.legacy?(params[:lang])
      render_api_error('旧ジャッジの言語ではデバッグ提出できません。', status: :unprocessable_content)
      return
    end

    # TLE ノックアウトは新しいジャッジ（worker）だけが対応している
    tle_knockout = ActiveModel::Type::Boolean.new.cast(params[:tle_knockout]) || false
    if tle_knockout && Language.legacy?(params[:lang])
      render_api_error('旧ジャッジの言語では TLE ノックアウトを使えません。', status: :unprocessable_content)
      return
    end

    # インタラクティブ問題は interactor が無いと判定できず、旧ジャッジは判定方式を知らない
    if problem.interactive? && !problem.interactor?
      render_api_error('この問題は interactor が設定されていません。', status: :unprocessable_content)
      return
    end
    if problem.interactive? && Language.legacy?(params[:lang])
      render_api_error('旧ジャッジの言語ではインタラクティブ問題に提出できません。', status: :unprocessable_content)
      return
    end

    # ソースを読む。上限 + 1 バイトまでしか読まないので、巨大なボディでメモリを使い切らない
    source = request.body.read(Limits::MAX_SOURCE_BYTES + 1).to_s
    if source.bytesize > Limits::MAX_SOURCE_BYTES
      render_api_error("ソースが大きすぎます。#{Limits::MAX_SOURCE_BYTES / 1024} KiB 以下にしてください。",
                       status: :content_too_large)
      return
    end
    source.force_encoding(Encoding::UTF_8)
    # 不正なバイトがあると、詳細の serializer が JSON を作るときに 500 になる (strip も例外になるので先に確かめる)
    unless source.valid_encoding?
      render_api_error('ソースが UTF-8 ではありません。', status: :unprocessable_content)
      return
    end
    if source.strip.empty?
      render_api_error('ソースが空です。', status: :unprocessable_content)
      return
    end

    # ロックの外での事前の確認 (失敗したらアップロードしない)。保存の直前にロックの中でもう一度確かめる
    limit = check_submit_limit(problem)
    return render_submit_limit(limit) if limit.present?

    limit = _submit(problem, source, debug: debug, tle_knockout: tle_knockout)
    render_submit_limit(limit) if limit.present?
  end

  def toggle_published
    submission = Submission.find(params[:id])
    authorize [:api, submission], :toggle_published?

    submission.public = !submission.public
    submission.save
    render json: { public: submission.public }
  end

  private

  # @param contest [Contest]
  # @param user_ids [Array<Integer>]
  def render_user_submissions(contest, user_ids)
    submissions(
      Submission.includes(problem: :testcase_sets)
            .preload(:testcase_results)
            .eager_load(:user)
            .joins(problem: :contest)
            .where("contests.slug = ?", contest.slug)
            .where(user_id: user_ids)
            .page(params[:page] || 1)
            .per(params[:count] || 20),
      contest.problems.pluck(:id),
      params[:options]
    )
  end

  # @param skipped_ids [Set<Integer>] TLE ノックアウトで飛ばしたテストケースの id
  def testcase_set_map(in_contest, testcase_results_map, testcase_set, skipped_ids = Set.new)
    min_id = 2.pow(63)
    max_id = -(2.pow(63))

    case testcase_set.aggregate_type
    when 'min'
      score = min_id
    when 'max'
      score = max_id
    when 'all'
      score = testcase_set.points
    else
      score = 0
    end
    res = Hash.new(0)

    testcase_set.testcases.each do |testcase|
      # @type [TestcaseResult]
      result = testcase_results_map[testcase.id]
      if result.nil?
        if skipped_ids.include?(testcase.id)
          res['SKIP'] += 1
          score = 0 if testcase_set.aggregate_type == 'all'
        end
        next
      end
      res[result.status] += 1
      case testcase_set.aggregate_type
      when 'all'
        if result.status != 'AC'
          score = 0
        end
      when 'max'
        if result.score.present? && score < result.score
          score = result.score
        end
      when 'min'
        if result.score.present? && score > result.score
          score = result.score
        end
      when 'sum'
        if result.score.present?
          score += result.score
        end
      else
        # unreachable
      end
    end

    {
      name: testcase_set.name,
      score: testcase_set.points,
      point: score,
      results: res,
      testcases: in_contest ? nil : testcase_set.testcases.map { |x| x.name },
    }
  end

  SORT_TABLE = {
    'date' => %w[created_at],
    'user' => %w[users.name],
    'lang' => %w[lang],
    'score' => %w[point],
    'status' => %w[status],
    'executionTime' => %w[execution_time],
    'executionMemory' => %w[execution_memory],
  }.freeze

  FILTER_TABLE = {
    'user' => 'users.name',
    'task' => 'problems.slug',
    'status' => 'status',
    'lang_group' => 'lang',
  }.freeze

  # @param submissions [ActiveRecord::Relation<Submission>]
  def submissions(submissions, problem_ids, options)
    if options.present?
      # 旧形式: options=<JSON> ({ sort: [{target, desc}], filter: [{target, value}] })
      options_data = JSON.parse(options)
      sort = (options_data['sort'] || []).map { |obj| [obj['target'], obj['desc'].present?] }
      filter = (options_data['filter'] || []).to_h { |obj| [obj['target'], obj['value']] }
    else
      # 新形式: sort=-date,user&user=foo&task[]=A&status[]=AC&lang_group[]=python
      sort = parse_sort_param(params[:sort])
      filter = FILTER_TABLE.keys.filter_map do |target|
        value = params[target]
        # 文字列か文字列の配列のみ受け付ける
        value = value.grep(String).compact_blank if value.is_a?(Array)
        [target, value] if value.is_a?(String) || value.is_a?(Array)
      end.to_h
    end
    submissions = apply_sort(submissions, sort)
    submissions = apply_filter(submissions, filter)

    all_testcases = get_testcases(problem_ids)
    submissions = submissions.order(created_at: :desc)
    pagination_data = pagination(submissions)

    data = submissions.map do |submission|
      # @type [Array<ActiveSupport::TimeWithZone>]
      c_testcases = all_testcases[submission.problem_id]&.map { |x| x.created_at }

      if c_testcases.nil?
        testcase_count = 0
      else
        idx = c_testcases.bsearch_index { |t| t > submission.updated_at }
        testcase_count = idx.nil? ? c_testcases.length : idx
      end

      SubmissionSerializer::new(submission, result_count: submission.testcase_results.size, testcase_count: testcase_count)
    end

    render json: { data: data, meta: pagination_data }
  end

  # "-date,user" を [["date", true], ["user", false]] に変換する
  # @return [Array<Array(String, Boolean)>]
  def parse_sort_param(sort)
    return [] unless sort.is_a?(String)

    sort.split(',').map(&:strip).compact_blank.map do |item|
      item.start_with?('-') ? [item[1..], true] : [item, false]
    end
  end

  # @param submissions [ActiveRecord::Relation<Submission>]
  # @param sort [Array<Array(String, Boolean)>] [target, desc] の配列
  def apply_sort(submissions, sort)
    sort.each do |target, desc|
      if target == 'task'
        direction = desc ? 'DESC' : 'ASC'
        submissions = submissions.order(Arel.sql("CHAR_LENGTH(problems.position) #{direction}"), Arel.sql("problems.position #{direction}"))
      elsif SORT_TABLE.key?(target)
        # 未知の target は無視する
        SORT_TABLE[target].each { |column| submissions = submissions.order(column => desc ? :desc : :asc) }
      end
    end
    submissions
  end

  # @param submissions [ActiveRecord::Relation<Submission>]
  # @param filter [Hash{String => String, Array<String>}]
  def apply_filter(submissions, filter)
    filter.each do |target, value|
      column = FILTER_TABLE[target]
      next if column.nil? || value.blank?

      value = Language.langs_for_groups(value) if target == 'lang_group'
      submissions = submissions.where(column => value)
    end
    submissions
  end


  # @param problem [Problem]
  # @return [Integer, NilClass]
  def check_submit_limit(problem)
    if policy([:api, problem]).admin_or_writer?
      return nil
    end
    latest_submissions = Submission
                           .where(user: current_user)
                           .where.not(status: %w[IE CE])
                           .order(created_at: :desc)
                           .limit(2).to_a

    if latest_submissions.length >= 2 && problem.submission_limit_2 > 0&&
      (remain2 = Time.zone.now - latest_submissions[1].created_at - problem.submission_limit_2) < 0
      return -remain2
    end
    if latest_submissions.length >= 1 && problem.submission_limit_1 > 0 &&
        (remain1 = Time.zone.now - latest_submissions[0].created_at - problem.submission_limit_1) < 0
      return -remain1
    end

    nil
  end

  # 提出制限に掛かっていることを 425 で返す
  # @param limit [Float] あと何秒で提出できるか
  def render_submit_limit(limit)
    limit = limit.floor
    response.set_header('Retry-After', limit)
    render_api_error("提出制限により、#{limit} 秒後までは提出できません。", status: :too_early)
  end

  def check_submission_memory_limit!(problem, lang)
    if ProblemMemoryLimit.legacy_unsupported?(problem, lang)
      raise ProblemMemoryLimit::UnsupportedLegacySubmissions.new(1)
    end
  end

  # ソースをアップロードして保存する。同じユーザーの同時リクエストですり抜けないよう、
  # 問題を共有ロックして設定変更を待ち、ユーザーを排他ロックして同じユーザーの提出を直列にする。
  # @param [Problem] problem
  # @param [Boolean] debug デバッグ提出（judge の worker が各テストケースの出力を保存する）
  # @param [Boolean] tle_knockout TLE ノックアウトを希望するか（問題で使えなければ黙って無効にする）
  # @return [Float, NilClass] 提出制限に掛かったとき、あと何秒で提出できるか。保存できたら nil
  def _submit(problem, source, debug: false, tle_knockout: false)
    save_path = make_path

    submission = current_user.submissions.new
    submission.problem_id = problem.id
    submission.path = save_path
    submission.lang = params[:lang]
    submission.status = 'WJ'
    submission.public = !problem.check_admin_or_writer_or_tester(current_user)
    submission.output_capture = 'all' if debug
    submission.tle_knockout = tle_knockout && problem.tle_knockout_enabled?

    # ロックの外でアップロードする (ロックを持つ時間を短くするため)
    Utils::GoogleCloudStorageClient::upload_source(save_path, source)

    limit = nil
    begin
      problem.with_lock('FOR SHARE') do
        check_submission_memory_limit!(problem, submission.lang)
        current_user.with_lock do
          limit = check_submit_limit(problem)
          submission.save! if limit.nil?
        end
      end
    rescue StandardError
      Utils::GoogleCloudStorageClient.delete_source(save_path)
      raise
    end

    Utils::GoogleCloudStorageClient.delete_source(save_path) if limit.present?
    limit
  end

  def get_testcases(problem_ids)
    Testcase.where(problem_id: problem_ids)
        .select(:problem_id, :created_at)
        .order(:created_at)
        .to_a
        .group_by { |t| t.problem_id }
  end

  # pathを生やす
  def make_path
    "submit_sources/#{SecureRandom.uuid}"
  end
end
