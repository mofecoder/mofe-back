# frozen_string_literal: true

require 'test_helper'

class Api::TestcaseControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
    @problem = problems(:writer_problem)
    @testcase = testcases(:one)
    @testcase_set = testcase_sets(:one)
  end

  # 作成・更新・アップロードは Google Cloud Storage にアクセスするため、
  # 早期リターンするケース以外はテストしない。

  # --- authenticate_writer! ---

  test "index returns 401 when not authenticated" do
    get api_problem_testcases_url(problem_id: @problem.id)
    assert_response :unauthorized
  end

  test "index returns 403 for a member" do
    sign_in_as @member
    get api_problem_testcases_url(problem_id: @problem.id)
    assert_response :forbidden
  end

  test "index returns 403 for a writer who does not own the problem" do
    sign_in_as @writer
    get api_problem_testcases_url(problem_id: problems(:admin_problem).id)
    assert_response :forbidden
  end

  # --- index ---

  test "index returns testcases and testcase sets for the problem writer" do
    sign_in_as @writer
    get api_problem_testcases_url(problem_id: @problem.id)
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal [@testcase_set.id], body['testcase_sets'].map { |s| s['id'] }
    assert_equal [@testcase.id], body['testcases'].map { |t| t['id'] }
    # testcase_sets の並び順に対応した所属フラグが返る
    assert_equal [true], body['testcases'].first['testcase_sets']
  end

  test "index returns 200 for an admin" do
    sign_in_as @admin
    get api_problem_testcases_url(problem_id: @problem.id)
    assert_response :success
  end

  # --- show ---

  test "show returns the testcase for the problem writer" do
    sign_in_as @writer
    get api_problem_testcase_url(problem_id: @problem.id, id: @testcase.id)
    assert_response :success
    assert_equal @testcase.name, JSON.parse(response.body)['name']
  end

  test "show returns 404 for a testcase of another problem" do
    sign_in_as @admin
    get api_problem_testcase_url(problem_id: @problem.id, id: testcases(:two).id)
    assert_response :not_found
  end

  # --- create ---

  test "create returns 400 for a duplicated testcase name" do
    sign_in_as @writer
    post api_problem_testcases_url(problem_id: @problem.id),
         params: { testcase: { name: @testcase.name, input: 'a', output: 'b' } }
    assert_response :bad_request
  end

  # --- destroy ---

  test "destroy soft-deletes the testcase" do
    sign_in_as @writer
    delete api_problem_testcase_url(problem_id: @problem.id, id: @testcase.id)
    assert_response :no_content

    assert_not Testcase.exists?(@testcase.id)
    assert Testcase.with_discarded.exists?(@testcase.id)
  end

  # --- delete_multiple ---

  test "delete_multiple soft-deletes the given testcases" do
    sign_in_as @writer
    delete delete_multiple_api_problem_testcases_url(problem_id: @problem.id),
           params: { testcases: [@testcase.id] }
    assert_response :no_content
    assert_not Testcase.exists?(@testcase.id)
  end

  # --- change_state ---

  # params[:state] は真偽値として評価されるため、フォーム形式だと文字列 "false" が
  # 真になってしまう。フロントエンドと同じく JSON で送る。
  test "change_state detaches the testcase from the set when state is false" do
    sign_in_as @writer
    assert_difference -> { TestcaseTestcaseSet.count }, -1 do
      patch change_state_api_problem_testcase_url(problem_id: @problem.id, id: @testcase.id),
            params: { testcase_set_id: @testcase_set.id, state: false }, as: :json
    end
    assert_response :no_content
  end

  test "change_state is a no-op when the testcase is already in the set" do
    sign_in_as @writer
    assert_no_difference -> { TestcaseTestcaseSet.count } do
      patch change_state_api_problem_testcase_url(problem_id: @problem.id, id: @testcase.id),
            params: { testcase_set_id: @testcase_set.id, state: true }, as: :json
    end
    assert_response :no_content
  end

  test "change_state returns 404 for a testcase set of another problem" do
    sign_in_as @admin
    patch change_state_api_problem_testcase_url(problem_id: @problem.id, id: @testcase.id),
          params: { testcase_set_id: testcase_sets(:two).id, state: true }, as: :json
    assert_response :not_found
  end

  # --- change_state_multiple ---

  test "change_state_multiple attaches the testcases to the set" do
    set = @problem.testcase_sets.create!(name: 'extra', points: 10, is_sample: false)

    sign_in_as @writer
    assert_difference -> { TestcaseTestcaseSet.count }, 1 do
      patch change_state_multiple_api_problem_testcases_url(problem_id: @problem.id),
            params: { testcase_ids: [@testcase.id], testcase_set_id: set.id }
    end
    assert_response :no_content
  end

  # --- upload (zip のサイズの上限) ---

  def upload_zip(path, overwrite: false)
    post upload_api_problem_testcases_url(problem_id: @problem.id),
         params: { file: Rack::Test::UploadedFile.new(path, 'application/zip') }.merge(overwrite ? { overwrite: 1 } : {})
  end

  def build_zip(entries)
    file = Tempfile.new(['testcases', '.zip'])
    file.close
    Zip::OutputStream.open(file.path) do |zip|
      entries.each do |name, content|
        zip.put_next_entry(name)
        zip.write(content)
      end
    end
    file
  end

  def stub_gcs(name, impl)
    client = Utils::GoogleCloudStorageClient
    original = client.method(name)
    client.define_singleton_method(name, impl)
    yield
  ensure
    client.define_singleton_method(name, original)
  end

  # 定数を一時的に差し替える
  def with_limit(name, value)
    original = Limits.const_get(name)
    Limits.send(:remove_const, name)
    Limits.const_set(name, value)
    yield
  ensure
    Limits.send(:remove_const, name)
    Limits.const_set(name, original)
  end

  test "upload returns 400 when no file is sent" do
    sign_in_as @writer
    post upload_api_problem_testcases_url(problem_id: @problem.id)
    assert_response :bad_request
  end

  test "upload returns 422 for a zip bomb and creates no testcase" do
    sign_in_as @writer
    stub_gcs(:upload_input, ->(*) { flunk '展開してはいけない' }) do
      assert_no_difference -> { Testcase.count } do
        upload_zip(file_fixture('zip_bomb.zip'))
      end
    end
    assert_response :unprocessable_content
  end

  test "upload returns 422 when the zip has too many files" do
    sign_in_as @writer
    zip = build_zip((0..Limits::MAX_ZIP_ENTRIES).map { |i| ["input/c#{i}.txt", '1'] })
    assert_no_difference -> { Testcase.count } do
      upload_zip(zip.path)
    end
    assert_response :unprocessable_content
  ensure
    zip&.unlink
  end

  test "upload returns 413 when the zip file is too large" do
    sign_in_as @writer
    zip = build_zip([['input/a.txt', '1'], ['output/a.txt', '1']])
    with_limit(:MAX_ZIP_BYTES, 10) do
      upload_zip(zip.path)
    end
    assert_response :content_too_large
  ensure
    zip&.unlink
  end

  test "upload returns 422 when the unpacked size exceeds the limit" do
    sign_in_as @writer
    zip = build_zip([['input/a.txt', 'x' * 100], ['output/a.txt', 'x' * 100]])
    with_limit(:MAX_ZIP_EXPANDED_BYTES, 150) do
      upload_zip(zip.path)
    end
    assert_response :unprocessable_content
  ensure
    zip&.unlink
  end

  test "upload returns 400 for a zip without any files" do
    sign_in_as @writer
    zip = build_zip([])
    upload_zip(zip.path)
    assert_response :bad_request
  ensure
    zip&.unlink
  end

  test "upload creates testcases from a valid zip" do
    sign_in_as @writer
    zip = build_zip([['input/new_a.txt', "1\r\n"], ['output/new_a.txt', "2\n"]])
    @problem.testcase_sets.find_or_create_by!(name: 'all') { |set| set.assign_attributes(points: 0, aggregate_type: 'all', is_sample: false) }
    uploaded = []
    stub_gcs(:upload_input, ->(_uuid, name, data) { uploaded << ['in', name, data] }) do
      stub_gcs(:upload_output, ->(_uuid, name, data) { uploaded << ['out', name, data] }) do
        assert_difference -> { @problem.testcases.count }, 1 do
          upload_zip(zip.path)
        end
      end
    end
    assert_response :success
    assert_equal [['in', 'new_a', "1\n"], ['out', 'new_a', "2\n"]], uploaded
  ensure
    zip&.unlink
  end

end
