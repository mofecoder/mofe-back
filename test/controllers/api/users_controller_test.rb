# frozen_string_literal: true

require 'test_helper'

class Api::UsersControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
  end

  def teardown
    Rails.cache.clear
    super
  end

  # Minitest 6 には stub が無いので、ブロックの間だけ特異メソッドで差し替える
  def with_stub(obj, name, impl)
    original = obj.singleton_class.instance_method(name) if obj.singleton_class.method_defined?(name, false)
    obj.define_singleton_method(name, &impl)
    yield
  ensure
    if original
      obj.define_singleton_method(name, original)
    else
      obj.singleton_class.remove_method(name)
    end
  end

  # --- index ---

  test "index returns 401 when not authenticated" do
    get api_users_url
    assert_response :unauthorized
  end

  test "index returns 403 for a member" do
    sign_in_as @member
    get api_users_url
    assert_response :forbidden
  end

  test "index returns 403 for a writer" do
    sign_in_as @writer
    get api_users_url
    assert_response :forbidden
  end

  test "index returns every user for an admin" do
    sign_in_as @admin
    get api_users_url
    assert_response :success

    names = JSON.parse(response.body).map { |u| u['name'] }
    assert_includes names, @member.name
    assert_includes names, @writer.name
  end

  # --- update ---

  test "update returns 401 when not authenticated" do
    patch api_user_url(id: @member.id), params: { user: { name: @member.name } }
    assert_response :unauthorized
  end

  test "update returns 403 when a member targets another user" do
    sign_in_as @member
    patch api_user_url(id: @admin.id), params: { user: { name: 'whatever' } }
    assert_response :forbidden
  end

  test "update succeeds when a member targets themselves" do
    sign_in_as @member
    patch api_user_url(id: @member.id), params: { user: { name: @member.name } }
    assert_response :no_content
  end

  test "update returns 409 when changing the name to a different one" do
    sign_in_as @member
    patch api_user_url(id: @member.id), params: { user: { name: 'newname' } }
    assert_response :conflict
    assert_equal 'member_test', @member.reload.name
  end

  test "update returns 409 when the name has already been capitalised once" do
    @member.update!(name: 'Member_test')

    sign_in_as @member
    patch api_user_url(id: @member.id), params: { user: { name: 'MEMBER_TEST' } }
    assert_response :conflict
  end

  test "update allows fixing the letter case of the name" do
    sign_in_as @member
    patch api_user_url(id: @member.id), params: { user: { name: 'Member_Test' } }
    assert_response :no_content
    assert_equal 'Member_Test', @member.reload.name
  end

  test "update changes the target user, not the admin who sends the request" do
    sign_in_as @admin
    patch api_user_url(id: @member.id), params: { user: { name: 'Member_Test' } }
    assert_response :no_content
    assert_equal 'Member_Test', @member.reload.name
    assert_equal 'admin_test', @admin.reload.name
  end

  # --- update_admin ---

  test "update_admin returns 401 when not authenticated" do
    patch update_admin_api_user_url(id: @member.id), params: { user: { role: 'writer' } }
    assert_response :unauthorized
  end

  test "update_admin returns 403 for a member" do
    sign_in_as @member
    patch update_admin_api_user_url(id: @writer.id), params: { user: { role: 'admin' } }
    assert_response :forbidden
  end

  test "update_admin changes the role for an admin" do
    sign_in_as @admin
    patch update_admin_api_user_url(id: @member.id), params: { user: { role: 'writer' } }
    assert_response :no_content
    assert_equal 'writer', @member.reload.role
  end

  # --- generate_writer_request_code ---

  test "generate_writer_request_code returns 401 when not authenticated" do
    post generate_writer_request_code_api_user_url(id: @member.id)
    assert_response :unauthorized
  end

  test "generate_writer_request_code returns 403 when a member targets another user" do
    sign_in_as @member
    post generate_writer_request_code_api_user_url(id: @writer.id)
    assert_response :forbidden
    assert_nil @writer.reload.writer_request_code
  end

  test "generate_writer_request_code succeeds for oneself" do
    sign_in_as @member
    post generate_writer_request_code_api_user_url(id: @member.id)
    assert_response :no_content
    assert @member.reload.writer_request_code.present?
  end

  test "generate_writer_request_code succeeds for an admin targeting another user" do
    sign_in_as @admin
    post generate_writer_request_code_api_user_url(id: @member.id)
    assert_response :no_content
    assert @member.reload.writer_request_code.present?
  end

  test "generate_writer_request_code returns 409 when a code already exists" do
    @member.update!(writer_request_code: 'existing-code')

    sign_in_as @member
    post generate_writer_request_code_api_user_url(id: @member.id)
    assert_response :conflict

    assert_equal 'existing-code', @member.reload.writer_request_code
  end

  # --- update_rating (POST: 開始 / GET: 進捗) ---

  test "update_rating returns 401 when not authenticated" do
    post update_rating_api_users_url
    assert_response :unauthorized
  end

  test "update_rating returns 403 for a member and a writer" do
    [@member, @writer].each do |user|
      sign_in_as user
      post update_rating_api_users_url
      assert_response :forbidden
    end
  end

  test "rating_update_status returns 401 when not authenticated" do
    get update_rating_api_users_url
    assert_response :unauthorized
  end

  test "rating_update_status returns 403 for a member and a writer" do
    [@member, @writer].each do |user|
      sign_in_as user
      get update_rating_api_users_url
      assert_response :forbidden
    end
  end

  test "update_rating starts the update and rejects a second request while running" do
    @member.update!(atcoder_id: 'member_ac')
    sign_in_as @admin

    with_stub(AtcoderRatingUpdater, :run_async, -> {}) do
      post update_rating_api_users_url
      assert_response :accepted
      body = JSON.parse(response.body)
      assert_equal true, body['running']
      assert_equal 0, body['current']
      assert_equal 1, body['total']

      post update_rating_api_users_url
      assert_response :conflict
      assert_equal 'レーティングを更新中です。', JSON.parse(response.body)['error']
    end
  end

  test "rating_update_status returns the saved progress" do
    AtcoderRatingUpdater.write_status(running: true, current: 3, total: 10, failed: 1)

    sign_in_as @admin
    get update_rating_api_users_url
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal true, body['running']
    assert_equal 3, body['current']
    assert_equal 10, body['total']
    assert_equal 1, body['failed']
  end

  test "rating_update_status returns an idle status before any run" do
    sign_in_as @admin
    get update_rating_api_users_url
    assert_response :success

    body = JSON.parse(response.body)
    assert_equal false, body['running']
    assert_equal 0, body['total']
  end

  test "AtcoderRatingUpdater#perform keeps going when one user fails" do
    @member.update!(atcoder_id: 'member_ac')
    @writer.update!(atcoder_id: 'writer_ac')

    with_stub(AtcoderRatingUpdater, :run_async, -> {}) do
      assert AtcoderRatingUpdater.start!
    end

    fetch = lambda do |atcoder_id|
      raise 'boom' if atcoder_id == 'member_ac'

      1234
    end

    updater = AtcoderRatingUpdater.new
    with_stub(updater, :sleep, ->(_sec) {}) do
      with_stub(AtcoderRatingUpdater, :fetch_rating, fetch) do
        updater.perform
      end
    end

    assert_equal 1234, @writer.reload.atcoder_rating
    assert_nil @member.reload.atcoder_rating

    status = AtcoderRatingUpdater.status
    assert_equal false, status[:running]
    assert_equal 2, status[:current]
    assert_equal 1, status[:failed]
    assert_not_nil status[:finished_at]
    assert_not Rails.cache.exist?(AtcoderRatingUpdater::LOCK_KEY)
  end
end
