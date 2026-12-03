# frozen_string_literal: true

require 'test_helper'

class Api::ProblemsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
    @writer_problem = problems(:writer_problem)
    @admin_problem = problems(:admin_problem)
    @standalone_problem = problems(:standalone_problem)
  end

  # --- index ---

  test "index returns 401 when not authenticated" do
    get api_problems_url
    assert_response :unauthorized
  end

  test "index returns an empty list for a member without problems" do
    sign_in_as @member
    get api_problems_url
    assert_response :success
    assert_empty JSON.parse(response.body)
  end

  test "index returns only the writer's own problems" do
    sign_in_as @writer
    get api_problems_url
    assert_response :success

    ids = JSON.parse(response.body).map { |p| p['id'] }
    assert_includes ids, @writer_problem.id
    assert_not_includes ids, @admin_problem.id
  end

  test "index includes editable problems in contests administered by a member" do
    @member.contest_admins.create!(contest: @writer_problem.contest)
    sign_in_as @member

    get api_problems_url
    assert_response :success
    assert_equal [@writer_problem.id], JSON.parse(response.body).pluck('id')

    get api_problem_url(id: @writer_problem.id)
    assert_response :success
    assert_equal true, JSON.parse(response.body)['can_edit']
  end

  test "index includes approved tested problems when requested and does not mark owned problems as tested" do
    @writer.tester_relations.create!(problem: @admin_problem, approved: true)
    @writer.tester_relations.create!(problem: @writer_problem, approved: true)
    sign_in_as @writer

    get api_problems_url, params: { include_tested: 'true' }
    assert_response :success

    rows = JSON.parse(response.body)
    assert_equal [@standalone_problem.id, @admin_problem.id, @writer_problem.id], rows.pluck('id')
    assert_equal [false, true, false], rows.pluck('tester')
  end

  test "index excludes tested problems when include_tested is missing or explicitly false" do
    @writer.tester_relations.create!(problem: @admin_problem, approved: true)
    sign_in_as @writer

    [{}, { include_tested: 'false' }, { include_tested: '0' }].each do |query|
      get api_problems_url, params: query
      assert_response :success
      rows = JSON.parse(response.body)
      assert_equal [@standalone_problem.id, @writer_problem.id], rows.pluck('id')
      assert_equal [false, false], rows.pluck('tester')
    end
  end

  test "index returns only approved, kept tested problems for a member with include_tested" do
    @member.tester_relations.create!(problem: @writer_problem, approved: true)
    @member.tester_relations.create!(problem: @admin_problem, approved: false)
    @member.tester_relations.create!(problem: @standalone_problem, approved: true).discard!
    sign_in_as @member

    get "#{api_problems_url}?include_tested"
    assert_response :success
    rows = JSON.parse(response.body)
    assert_equal [@writer_problem.id], rows.pluck('id')
    assert_equal [true], rows.pluck('tester')
  end

  test "index returns every problem for an admin even with include_tested" do
    @admin.tester_relations.create!(problem: @writer_problem, approved: true)
    sign_in_as @admin
    get api_problems_url, params: { include_tested: 'true' }
    assert_response :success

    rows = JSON.parse(response.body)
    assert_equal Problem.order(id: :desc).pluck(:id), rows.pluck('id')
    assert_equal [@writer_problem.id], rows.select { |row| row['tester'] }.pluck('id')
  end

  # --- show ---

  test "show returns 401 when not authenticated" do
    get api_problem_url(id: @writer_problem.id)
    assert_response :unauthorized
  end

  test "show returns 403 for a member" do
    sign_in_as @member
    get api_problem_url(id: @writer_problem.id)
    assert_response :forbidden
  end

  test "show returns 200 for the problem writer" do
    sign_in_as @writer
    get api_problem_url(id: @writer_problem.id)
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal @writer_problem.id, body['id']
    assert_equal true, body['can_edit']
  end

  test "show returns 200 for an approved tester" do
    TesterRelation.create!(problem: @writer_problem, user: @member, approved: true)

    sign_in_as @member
    get api_problem_url(id: @writer_problem.id)
    assert_response :success
    assert_equal false, JSON.parse(response.body)['can_edit']
  end

  test "show returns 403 for a tester who is not approved yet" do
    TesterRelation.create!(problem: @writer_problem, user: @member, approved: false)

    sign_in_as @member
    get api_problem_url(id: @writer_problem.id)
    assert_response :forbidden
  end

  test "show returns 200 for an admin" do
    sign_in_as @admin
    get api_problem_url(id: @writer_problem.id)
    assert_response :success
  end

  test "show returns 404 for an unknown problem" do
    sign_in_as @admin
    get api_problem_url(id: 0)
    assert_response :not_found
  end

  # --- create ---

  test "create returns 401 when not authenticated" do
    post api_problems_url, params: { problem: valid_problem_params }
    assert_response :unauthorized
  end

  test "create returns 403 for a member" do
    sign_in_as @member
    post api_problems_url, params: { problem: valid_problem_params }
    assert_response :forbidden
  end

  test "create succeeds for a writer" do
    sign_in_as @writer
    assert_difference -> { Problem.count }, 1 do
      post api_problems_url, params: { problem: valid_problem_params }
    end
    assert_response :created

    created = Problem.find(JSON.parse(response.body)['id'])
    assert_equal @writer.id, created.writer_user_id
    assert created.uuid.present?
  end

  test "create builds exactly one sample and one all testcase set" do
    sign_in_as @writer
    post api_problems_url, params: { problem: valid_problem_params }
    assert_response :created

    created = Problem.find(JSON.parse(response.body)['id'])
    sets = created.testcase_sets.order(:id)
    assert_equal %w[sample all], sets.map(&:name)
    assert_equal [true, false], sets.map(&:is_sample)
    assert_equal [0, 100], sets.map(&:points)
  end

  # --- update ---

  test "update returns 401 when not authenticated" do
    patch api_problem_url(id: @writer_problem.id), params: { problem: { name: 'Renamed' } }
    assert_response :unauthorized
  end

  test "update returns 403 for a member" do
    sign_in_as @member
    patch api_problem_url(id: @writer_problem.id), params: { problem: { name: 'Renamed' } }
    assert_response :forbidden
  end

  test "update returns 403 for a writer who does not own the problem" do
    sign_in_as @writer
    patch api_problem_url(id: @admin_problem.id), params: { problem: { name: 'Renamed' } }
    assert_response :forbidden
  end

  test "update succeeds for the problem writer" do
    sign_in_as @writer
    patch api_problem_url(id: @writer_problem.id), params: { problem: { name: 'Renamed' } }
    assert_response :success
    assert_equal 'Renamed', @writer_problem.reload.name
  end

  test "update sets tle_knockout to true, false or back to the default" do
    sign_in_as @writer
    [true, false, nil].each do |value|
      patch api_problem_url(id: @writer_problem.id), params: { problem: { tle_knockout: value } }, as: :json
      assert_response :success
      [@writer_problem.reload.tle_knockout, JSON.parse(response.body)['tle_knockout']].each do |actual|
        value.nil? ? assert_nil(actual) : assert_equal(value, actual)
      end
    end
  end

  test "show returns tle_knockout and whether it is enabled" do
    sign_in_as @writer
    get api_problem_url(id: @writer_problem.id)
    body = JSON.parse(response.body)
    assert_nil body['tle_knockout']
    assert_equal true, body['tle_knockout_enabled']
    assert_not body.key?('tle_knockout_default')

    @writer_problem.testcase_sets.create!(name: 'partial', points: 50, is_sample: false, aggregate_type: :max)
    get api_problem_url(id: @writer_problem.id)
    assert_equal false, JSON.parse(response.body)['tle_knockout_enabled']
  end

  test "update returns 422 for invalid attributes" do
    sign_in_as @writer
    patch api_problem_url(id: @writer_problem.id), params: { problem: { submission_limit_1: -1 } }
    assert_response :unprocessable_entity
  end

  # --- download_checker / update_checker ---
  test "download_checker returns the source to the writer" do
    @writer_problem.update_columns(checker_path: 'checker_sources/problem-uuid')
    sign_in_as @writer
    paths = []
    stub_gcs(:get_source, ->(path) { paths << path; StringIO.new('int main(){}') }) do
      get api_problem_checker_url(problem_id: @writer_problem.id)
    end
    assert_response :success
    assert_equal 'int main(){}', response.body
    assert_equal ['checker_sources/problem-uuid'], paths
  end

  test "download_checker returns 401 when not authenticated" do
    get api_problem_checker_url(problem_id: @writer_problem.id)
    assert_response :unauthorized
  end

  test "download_checker returns 403 for a writer who does not own the problem" do
    sign_in_as @writer
    get api_problem_checker_url(problem_id: @admin_problem.id)
    assert_response :forbidden
  end

  test "update_checker returns 403 for a writer who does not own the problem" do
    sign_in_as @writer
    post api_problem_checker_url(problem_id: @admin_problem.id)
    assert_response :forbidden
  end

  # --- judge_type ---

  test "update sets judge_type without an interactor" do
    sign_in_as @writer
    patch api_problem_url(id: @writer_problem.id), params: { problem: { judge_type: 'interactive' } }, as: :json
    assert_response :success
    assert_equal 'interactive', @writer_problem.reload.judge_type
    assert_equal 'interactive', JSON.parse(response.body)['judge_type']

    patch api_problem_url(id: @writer_problem.id), params: { problem: { judge_type: 'batch' } }, as: :json
    assert_response :success
    assert_equal 'batch', @writer_problem.reload.judge_type
  end

  test "update returns 422 for an unknown judge_type" do
    sign_in_as @writer
    patch api_problem_url(id: @writer_problem.id), params: { problem: { judge_type: 'special' } }, as: :json
    assert_response :unprocessable_entity
    assert JSON.parse(response.body).dig('details', 'judge_type').present?
    assert_equal 'batch', @writer_problem.reload.judge_type
  end

  test "show returns judge_type and interactor_path" do
    sign_in_as @writer
    get api_problem_url(id: @writer_problem.id)
    body = JSON.parse(response.body)
    assert_equal 'batch', body['judge_type']
    assert body.key?('interactor_path')
    assert_nil body['interactor_path']

    @writer_problem.update_columns(judge_type: 'interactive', interactor_path: 'interactor_sources/x')
    get api_problem_url(id: @writer_problem.id)
    body = JSON.parse(response.body)
    assert_equal 'interactive', body['judge_type']
    assert_equal 'interactor_sources/x', body['interactor_path']
  end

  # --- download_interactor / update_interactor ---

  # Utils::GoogleCloudStorageClient の特異メソッドを一時的に差し替える
  def stub_gcs(name, impl)
    client = Utils::GoogleCloudStorageClient
    original = client.method(name)
    client.define_singleton_method(name, impl)
    yield
  ensure
    client.define_singleton_method(name, original)
  end

  def interactor_file
    Rack::Test::UploadedFile.new(StringIO.new('#include "testlib.h"'), 'text/x-c', original_filename: 'interactor.cpp')
  end

  test "update_interactor returns 401 when not authenticated" do
    post api_problem_interactor_url(problem_id: @writer_problem.id), params: { file: interactor_file }
    assert_response :unauthorized
  end

  test "update_interactor returns 403 for a writer who does not own the problem" do
    sign_in_as @writer
    stub_gcs(:upload_source, ->(*) { flunk 'アップロードしてはいけない' }) do
      post api_problem_interactor_url(problem_id: @admin_problem.id), params: { file: interactor_file }
    end
    assert_response :forbidden
  end

  test "update_interactor returns 422 without a file" do
    sign_in_as @writer
    stub_gcs(:upload_source, ->(*) { flunk 'アップロードしてはいけない' }) do
      post api_problem_interactor_url(problem_id: @writer_problem.id)
    end
    assert_response :unprocessable_content
    assert_equal 'ファイルを選択してください。', JSON.parse(response.body)['error']
    assert_nil @writer_problem.reload.interactor_path
  end

  test "update_interactor uploads the source and stores its path" do
    @writer_problem.update_columns(uuid: 'problem-uuid')
    sign_in_as @writer
    uploaded = []
    stub_gcs(:upload_source, ->(name, content) { uploaded << [name, content] }) do
      post api_problem_interactor_url(problem_id: @writer_problem.id), params: { file: interactor_file }
    end
    assert_response :no_content
    assert_equal [['interactor_sources/problem-uuid', '#include "testlib.h"']], uploaded
    assert_equal 'interactor_sources/problem-uuid', @writer_problem.reload.interactor_path
  end

  test "download_interactor returns 401 when not authenticated" do
    get api_problem_interactor_url(problem_id: @writer_problem.id)
    assert_response :unauthorized
  end

  test "download_interactor returns 403 for a writer who does not own the problem" do
    @admin_problem.update_columns(interactor_path: 'interactor_sources/x')
    sign_in_as @writer
    get api_problem_interactor_url(problem_id: @admin_problem.id)
    assert_response :forbidden
  end

  test "download_interactor returns 404 without an interactor" do
    sign_in_as @writer
    stub_gcs(:get_source, ->(*) { flunk 'GCS を見ない' }) do
      [nil, ''].each do |path|
        @writer_problem.update_columns(interactor_path: path)
        get api_problem_interactor_url(problem_id: @writer_problem.id)
        assert_response :not_found
      end
    end
  end

  test "download_interactor returns the source to the writer" do
    @writer_problem.update_columns(interactor_path: 'interactor_sources/problem-uuid')
    sign_in_as @writer
    paths = []
    stub_gcs(:get_source, ->(path) { paths << path; StringIO.new('int main(){}') }) do
      get api_problem_interactor_url(problem_id: @writer_problem.id)
    end
    assert_response :success
    assert_equal 'int main(){}', response.body
    assert_equal 'text/x-c', response.media_type
    assert_equal ['interactor_sources/problem-uuid'], paths
  end

  test "download_interactor returns 404 when the source is gone" do
    @writer_problem.update_columns(interactor_path: 'interactor_sources/missing')
    sign_in_as @writer
    stub_gcs(:get_source, ->(*) { raise Google::Cloud::NotFoundError, 'gone' }) do
      get api_problem_interactor_url(problem_id: @writer_problem.id)
    end
    assert_response :not_found
  end

  private

  def valid_problem_params
    {
      name: 'New Problem', difficulty: 'easy', statement: 'statement',
      constraints: 'constraints', input_format: 'input', output_format: 'output'
    }
  end
end
