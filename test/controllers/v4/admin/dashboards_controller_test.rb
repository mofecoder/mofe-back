# frozen_string_literal: true

require 'test_helper'

class V4::Admin::DashboardsControllerTest < ActionDispatch::IntegrationTest
  ACTIONS = {
    judge: %w[now workers queue stuck alerts],
    submissions: %w[hours from to hourly by_status by_language by_worker wait recent_ie],
    code_tests: %w[total by_status bytes unknown_source_size daily expiring_soon expired top_users],
    uploads: %w[completed pending rejected deleted stale_pending quota_bytes top_users daily]
  }.freeze

  def url_for_action(action, **params)
    send("#{action}_v4_admin_dashboard_url", **params)
  end

  def json
    JSON.parse(response.body)
  end

  ACTIONS.each do |action, keys|
    test "#{action} は admin なら 200 で主要なキーを返す" do
      sign_in_as users(:admin_user)
      get url_for_action(action)
      assert_response :ok
      keys.each { |key| assert json.key?(key), "#{key} が無い" }
    end

    test "#{action} は writer と member には 403" do
      [users(:writer_user), users(:member_user)].each do |user|
        sign_in_as user
        get url_for_action(action)
        assert_response :forbidden
      end
    end

    test "#{action} は未ログインなら 403" do
      get url_for_action(action)
      assert_response :forbidden
    end
  end

  test "judge は worker の生死と、ステータスを配列で返す" do
    sign_in_as users(:admin_user)
    get judge_v4_admin_dashboard_url
    workers = json['workers'].index_by { |w| w['id'] }
    assert workers['worker-alive']['alive']
    refute workers['worker-dead']['alive']
    assert_equal %w[WJ WR CP WIP], json['queue']['submissions']['by_status'].map { |r| r['status'] }
  end

  test "submissions は hours を 1〜168 に丸める" do
    sign_in_as users(:admin_user)
    get submissions_v4_admin_dashboard_url(hours: 1000)
    assert_equal 168, json['hours']
    assert_equal 168, json['hourly'].size

    get submissions_v4_admin_dashboard_url(hours: 0)
    assert_equal 1, json['hours']
  end
end
