# frozen_string_literal: true

require 'test_helper'

class V4::CodeTestsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @member = users(:member_user)
    @writer = users(:writer_user)
    @contest = contests(:active_contest)
    @code_test = code_tests(:member_code_test)
  end

  # Utils::GoogleCloudStorageClient の特異メソッドを一時的に差し替える
  def stub_gcs(name, impl)
    client = Utils::GoogleCloudStorageClient
    original = client.method(name)
    client.define_singleton_method(name, impl)
    yield
  ensure
    client.define_singleton_method(name, original)
  end

  def no_upload(&)
    stub_gcs(:upload_source, ->(*) { flunk 'ソースをアップロードしてはいけない' }, &)
  end

  def create_code_test(lang: 'cpp23', stdin: "1 2\n", contest_slug: @contest.slug, source: 'int main(){}')
    post v4_code_tests_url, params: {
      code_test: { contest_slug: contest_slug, lang: lang, source: source, stdin: stdin }
    }, as: :json
  end

  def json
    JSON.parse(response.body)
  end

  # --- create ---

  test "create returns 401 when not authenticated" do
    no_upload { create_code_test }
    assert_response :unauthorized
  end

  test "create returns 422 and uploads nothing when the source is too large" do
    sign_in_as @member
    no_upload do
      with_judge_languages('both') do
        assert_no_difference -> { CodeTest.count } do
          create_code_test(source: 'a' * (Limits::MAX_SOURCE_BYTES + 1))
        end
      end
    end
    assert_response :unprocessable_content
    assert json['details'].key?('source_size')
  end

  test "create returns 422 and uploads nothing when the source is empty" do
    sign_in_as @member
    no_upload do
      with_judge_languages('both') do
        assert_no_difference -> { CodeTest.count } do
          create_code_test(source: '')
        end
      end
    end
    assert_response :unprocessable_content
  end

  test "create returns 422 and uploads nothing when the source is whitespace" do
    sign_in_as @member
    no_upload { with_judge_languages('both') { create_code_test(source: " \t\n") } }

    assert_response :unprocessable_content
    assert_equal 'ソースが空です。', json['error']
  end

  test "create returns 422 and uploads nothing when the parsed source bytes are invalid UTF-8" do
    sign_in_as @member
    # 不正な文字列は JSON にできないため、解析済みのリクエストにソースのバイト列を渡す
    parsed_params = { 'code_test' => { 'contest_slug' => @contest.slug, 'lang' => 'cpp23', 'source' => "\xFF".b } }
    no_upload do
      with_judge_languages('both') do
        post v4_code_tests_url, env: { 'action_dispatch.request.request_parameters' => parsed_params }
      end
    end

    assert_response :unprocessable_content
    assert_equal 'ソースが UTF-8 ではありません。', json['error']
  end

  test "create returns 400 when code_test is a scalar" do
    sign_in_as @member
    no_upload { post v4_code_tests_url, params: { code_test: 'abc' } }

    assert_response :bad_request
    assert_equal 'リクエストの形式が正しくありません。', json['error']
  end

  test "create uploads the source and creates a WJ code test" do
    sign_in_as @member
    uploaded = []
    stub_gcs(:upload_source, ->(name, content) { uploaded << [name, content] }) do
      with_judge_languages('both') do
        assert_difference -> { CodeTest.count }, 1 do
          create_code_test
        end
      end
    end
    assert_response :created

    code_test = CodeTest.order(:id).last
    assert_equal 'WJ', code_test.status
    assert_equal 'cpp23', code_test.lang
    assert_equal "1 2\n", code_test.standard_in
    assert_equal @contest, code_test.contest
    assert_equal 'int main(){}'.bytesize, code_test.source_size
    assert_equal @member, code_test.user
    assert_equal [[code_test.path, 'int main(){}']], uploaded
    assert code_test.path.start_with?('code_test_sources/')

    assert_equal code_test.id, json['id']
    assert_equal 'WJ', json['status']
    assert_not json.key?('path')
    assert_not json.key?('source')
  end

  [
    ['old', 'cpp23_gcc:12.2.0'],
    ['old', 'cpp23'],
    ['both', 'cpp23_gcc:12.2.0'],
    ['both', 'cpp'],
    ['new', 'python:3.11.4'],
    ['new', ''],
  ].each do |mode, lang|
    test "create rejects #{lang.inspect} in #{mode}" do
      sign_in_as @member
      no_upload do
        with_judge_languages(mode) do
          assert_no_difference -> { CodeTest.count } do
            create_code_test(lang: lang)
          end
        end
      end
      assert_response :unprocessable_content
      assert_equal 'この言語ではコードテストできません。', json['error']
    end
  end

  test "create rejects stdin longer than 100,000 characters" do
    sign_in_as @member
    no_upload do
      with_judge_languages('both') do
        assert_no_difference -> { CodeTest.count } do
          create_code_test(stdin: 'a' * (CodeTest::MAX_STDIN_CHARS + 1))
        end
      end
    end
    assert_response :unprocessable_content
    assert json.dig('details', 'standard_in').present?
  end

  test "create returns 409 while a code test is pending, and 201 after it finished" do
    sign_in_as @member
    with_judge_languages('both') do
      stub_gcs(:upload_source, ->(*) {}) { create_code_test }
      assert_response :created
      pending = CodeTest.order(:id).last

      %w[WJ CP WIP].each do |status|
        pending.update!(status: status)
        no_upload do
          assert_no_difference -> { CodeTest.count } do
            create_code_test
          end
        end
        assert_response :conflict, status
        assert_equal '実行中のコードテストがあります。', json['error']
      end

      pending.update!(status: 'OK')
      stub_gcs(:upload_source, ->(*) {}) { create_code_test }
      assert_response :created
    end
  end

  test "a pending code test of another user does not block" do
    CodeTest.create!(user: @writer, contest: @contest, lang: 'cpp23', path: CodeTest.make_path, status: 'WJ')
    sign_in_as @member
    stub_gcs(:upload_source, ->(*) {}) do
      with_judge_languages('both') { create_code_test }
    end
    assert_response :created
  end

  test "create returns 404 for an unknown contest" do
    sign_in_as @member
    no_upload do
      with_judge_languages('both') { create_code_test(contest_slug: 'no-such-contest') }
    end
    assert_response :not_found
  end

  # --- show ---

  test "show returns 401 when not authenticated" do
    get v4_code_test_url(@code_test)
    assert_response :unauthorized
  end

  test "show returns the own code test" do
    sign_in_as @member
    get v4_code_test_url(@code_test)
    assert_response :success
    assert_equal(
      %w[compile_error created_at execution_memory execution_time exit_code id lang standard_error
         standard_in standard_out status stderr_size stdout_size],
      json.keys.sort
    )
    assert_equal 'OK', json['status']
    assert_equal "3\n", json['standard_out']
    assert_equal 0, json['exit_code']
    assert_equal 2, json['stdout_size']
  end

  test "show returns 404 for a code test of another user" do
    sign_in_as @writer
    get v4_code_test_url(@code_test)
    assert_response :not_found
  end

  test "show returns 404 for an unknown id" do
    sign_in_as @member
    get v4_code_test_url(id: 0)
    assert_response :not_found
  end

  # --- latest ---

  def get_latest(contest_slug: @contest.slug)
    get latest_v4_code_tests_url, params: { contest_slug: contest_slug }
  end

  # path ごとのソースを返す get_source に差し替える
  def with_sources(sources, &)
    stub_gcs(:get_source, ->(path) { StringIO.new(sources.fetch(path).b) }, &)
  end

  def new_code_test(user:, contest: @contest, status: 'WJ')
    CodeTest.create!(user: user, contest: contest, lang: 'cpp23', path: CodeTest.make_path, status: status)
  end

  test "latest returns 401 when not authenticated" do
    get_latest
    assert_response :unauthorized
  end

  test "latest returns 404 for an unknown contest" do
    sign_in_as @member
    get_latest(contest_slug: 'no-such-contest')
    assert_response :not_found
  end

  test "latest returns null when there is no code test" do
    sign_in_as @writer
    stub_gcs(:get_source, ->(*) { flunk 'ソースを読んではいけない' }) { get_latest }
    assert_response :success
    assert_equal({ 'code_test' => nil }, json)
  end

  test "latest returns the own code test with the largest id in the contest" do
    newest = new_code_test(user: @member)
    # 他人の行と別のコンテストの行は、id が大きくても返さない
    new_code_test(user: @writer)
    new_code_test(user: @member, contest: contests(:ended_contest))

    sign_in_as @member
    with_sources(newest.path => "print('あ')\n") { get_latest }
    assert_response :success
    assert_equal newest.id, json.dig('code_test', 'id')
    assert_equal 'WJ', json.dig('code_test', 'status')
    assert_equal "print('あ')\n", json.dig('code_test', 'source')
    assert_not json['code_test'].key?('path')
  end

  test "latest does not return a code test of another user" do
    new_code_test(user: @writer)
    sign_in_as @member
    with_sources(@code_test.path => 'int main(){}') { get_latest }
    assert_response :success
    assert_equal @code_test.id, json.dig('code_test', 'id')
  end

  test "latest returns null source when the source cannot be read" do
    sign_in_as @member
    stub_gcs(:get_source, ->(*) { raise 'not found' }) { get_latest }
    assert_response :success
    assert_equal @code_test.id, json.dig('code_test', 'id')
    assert json['code_test'].key?('source')
    assert_nil json.dig('code_test', 'source')
  end
end
