# frozen_string_literal: true

# 管理画面のダッシュボード（admin だけ）。見るだけで、何も変更しない。
# 集計は app/services/admin_dashboard/ にある
class V4::Admin::DashboardsController < V4::ApplicationController
  before_action :authorize_dashboard

  # ジャッジの状況（worker、キュー、詰まり）。フロントが 10 秒ごとに取る
  def judge
    render json: AdminDashboard::Judge.new.call
  end

  # query: hours（1〜168、デフォルト 24）
  def submissions
    render json: AdminDashboard::SubmissionStats.new(hours: params[:hours]).call
  end

  def code_tests
    render json: AdminDashboard::CodeTestStats.new.call
  end

  def uploads
    render json: AdminDashboard::UploadStats.new.call
  end

  private

  def authorize_dashboard
    authorize :dashboard, :show?
  end
end
