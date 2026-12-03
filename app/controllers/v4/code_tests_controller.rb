# frozen_string_literal: true

# コードテスト。ソースを source バケットに置き、WJ の行を作る。実行は judge の worker が行う
class V4::CodeTestsController < V4::ApplicationController
  before_action :authenticate_user!

  # body: { code_test: { contest_slug, lang, source, stdin } }
  def create
    authorize CodeTest
    raw = params.fetch(:code_test, {})
    unless raw.is_a?(ActionController::Parameters)
      return render_api_error('リクエストの形式が正しくありません。', status: :bad_request)
    end

    permitted = raw.permit(:contest_slug, :lang, :source, :stdin)
    contest = Contest.find_by(slug: permitted[:contest_slug].to_s)
    return render_404 if contest.nil?

    unless Language.code_testable?(permitted[:lang])
      render_api_error('この言語ではコードテストできません。', status: :unprocessable_content)
      return
    end

    source = permitted[:source].to_s.dup.force_encoding(Encoding::UTF_8)
    unless source.valid_encoding?
      return render_api_error('ソースが UTF-8 ではありません。', status: :unprocessable_content)
    end
    if source.strip.empty?
      return render_api_error('ソースが空です。', status: :unprocessable_content)
    end

    code_test = current_user.code_tests.new(
      contest: contest, lang: permitted[:lang], standard_in: permitted[:stdin].to_s,
      path: CodeTest.make_path, status: 'WJ', source_size: source.bytesize
    )
    return render_validation_error(code_test) unless code_test.valid?

    # 同じユーザーの同時リクエストで 2 つ走らないよう、ユーザーの行をロックして確認から保存までを直列にする
    created = current_user.with_lock do
      next false if CodeTest.where(user: current_user).pending.exists?

      Utils::GoogleCloudStorageClient.upload_source(code_test.path, source)
      code_test.save!
    end

    if created
      render json: CodeTestBlueprint.render(code_test), status: :created
    else
      render_api_error('実行中のコードテストがあります。', status: :conflict)
    end
  end

  # 指定したコンテストでの自分の最新のコードテスト。無ければ code_test: null（200）を返す
  # query: contest_slug
  def latest
    authorize CodeTest, :latest?
    contest = Contest.find_by(slug: params[:contest_slug].to_s)
    return render_404 if contest.nil?

    code_test = policy_scope(CodeTest).where(contest: contest).order(id: :desc).first
    return render json: { code_test: nil } if code_test.nil?

    # 画面に戻せるよう、ソースもバケットから読んで返す（1 秒おきに呼ばれる show では読まない）
    render json: { code_test: CodeTestBlueprint.render_as_hash(code_test).merge(source: read_source(code_test)) }
  end

  def show
    code_test = policy_scope(CodeTest).find_by(id: params[:id])
    # 他人のものは無いものとして 404 にする
    if code_test.nil?
      skip_authorization
      render_404
      return
    end

    authorize code_test
    render json: CodeTestBlueprint.render(code_test)
  end

  private

  # 読めなくても結果は返せるので、失敗したら nil にする
  def read_source(code_test)
    Utils::GoogleCloudStorageClient.get_source(code_test.path).read.force_encoding('UTF-8')
  rescue StandardError => e
    Rails.logger.warn("コードテストのソースを読めませんでした (id=#{code_test.id}): #{e.class}: #{e.message}")
    nil
  end
end
