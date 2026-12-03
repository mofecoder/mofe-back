# frozen_string_literal: true

require 'test_helper'

class V4::ContestApplicationsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @admin = users(:admin_user)
    @member = users(:member_user)
    @writer = users(:writer_user)
  end

  def application_params(overrides = {})
    {
      name: '新しいコンテスト', slug: 'new-contest', description: '説明',
      start_at: 1.week.from_now.iso8601, end_at: (1.week.from_now + 2.hours).iso8601, message: 'お願いします'
    }.merge(overrides)
  end

  def apply(admin_names: [], **overrides)
    post v4_contest_applications_url,
         params: { contest_application: application_params(overrides).merge(admin_names: admin_names) }, as: :json
  end

  def create_application(user: @member, **attrs)
    ContestApplication.create!(
      { user: user, name: '申請', slug: 'pending-contest', start_at: 1.week.from_now,
        end_at: 1.week.from_now + 2.hours }.merge(attrs)
    )
  end

  test "create requires login" do
    apply

    assert_response :forbidden
  end

  test "a member can apply and admins are notified" do
    sign_in_as @member

    assert_enqueued_emails 1 do
      apply
    end

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal 'pending', body['status']
    assert_equal @member.name, body['applicant']
  end

  test "create uses defaults even when contest rules are supplied" do
    sign_in_as @member

    apply(standings_mode: 'icpc', penalty_time: 600)

    assert_response :created
    body = response.parsed_body
    application = ContestApplication.find(body['id'])
    assert_equal 'atcoder', application.standings_mode
    assert_equal 0, application.penalty_time
    refute body.key?('standings_mode')
    refute body.key?('penalty_time')
  end

  test "create keeps the named co-admins and skips the applicant" do
    sign_in_as @member

    apply(admin_names: [@writer.name.upcase, @member.name])

    assert_response :created
    assert_equal [@writer.name], JSON.parse(response.body)['admins']
  end

  test "create rejects unknown co-admins" do
    sign_in_as @member

    assert_no_difference -> { ContestApplication.count } do
      apply(admin_names: ['nobody_here'])
    end
    assert_response :unprocessable_content
    assert_includes JSON.parse(response.body)['error'], 'nobody_here'
  end

  test "create rejects a slug of an existing contest or a pending application" do
    sign_in_as @member
    apply(slug: contests(:active_contest).slug)
    assert_response :unprocessable_content

    create_application(user: @writer, slug: 'taken-slug')
    apply(slug: 'taken-slug')
    assert_response :unprocessable_content
  end

  test "create rejects an invalid slug and a start in the past" do
    sign_in_as @member

    apply(slug: 'Bad Slug!')
    assert_response :unprocessable_content

    apply(slug: 'applications')
    assert_response :unprocessable_content

    apply(start_at: 1.hour.ago.iso8601, end_at: 1.hour.from_now.iso8601)
    assert_response :unprocessable_content
  end

  test "create rejects an unknown kind" do
    sign_in_as @member

    assert_no_difference -> { ContestApplication.count } do
      apply(kind: 'unknown')
    end

    assert_response :unprocessable_content
    assert response.parsed_body['details'].key?('kind')
  end

  test "create is limited to three pending applications per user" do
    sign_in_as @member
    3.times { |i| create_application(slug: "pending-#{i}") }

    apply

    assert_response :unprocessable_content
  end

  test "index shows the applicant only their own applications" do
    mine = create_application
    other = create_application(user: @writer, slug: 'other-contest')

    sign_in_as @member
    get v4_contest_applications_url

    ids = JSON.parse(response.body).map { |a| a['id'] }
    assert_includes ids, mine.id
    assert_not_includes ids, other.id
  end

  test "index shows everything to an admin and filters by status" do
    pending = create_application
    done = create_application(user: @writer, slug: 'done-contest')
    done.update_columns(status: 'rejected')

    sign_in_as @admin
    get v4_contest_applications_url(status: 'pending')

    assert_equal [pending.id], JSON.parse(response.body).map { |a| a['id'] }
  end

  test "show is limited to the applicant, a named co-admin and admins" do
    application = create_application
    application.admin_users << @writer

    sign_in_as @member
    get v4_contest_application_url(application)
    assert_response :success

    sign_in_as @writer
    get v4_contest_application_url(application)
    assert_response :success

    sign_in_as users(:admin_user)
    get v4_contest_application_url(application)
    assert_response :success
  end

  test "show is forbidden for another user" do
    application = create_application
    other = User.create!(name: 'other_user', email: 'other@example.com', password: 'password',
                         password_confirmation: 'password', provider: 'email', uid: 'other@example.com',
                         confirmed_at: Time.current)

    sign_in_as other
    get v4_contest_application_url(application)

    assert_response :forbidden
  end

  test "the applicant can withdraw a pending application" do
    application = create_application
    sign_in_as @member

    delete v4_contest_application_url(application)

    assert_response :no_content
    assert_not ContestApplication.exists?(application.id)
  end

  test "a reviewed application cannot be withdrawn" do
    application = create_application
    application.update_columns(status: 'approved')
    sign_in_as @member

    delete v4_contest_application_url(application)

    assert_response :forbidden
  end

  test "approve creates the contest and makes the applicant its admin and a writer" do
    application = create_application(name: '申請 🏆', description: '説明 🎉')
    application.admin_users << @writer
    sign_in_as @admin

    assert_difference -> { Contest.count }, 1 do
      assert_enqueued_emails 1 do
        post approve_v4_contest_application_url(application), params: { comment: 'どうぞ' }, as: :json
      end
    end

    assert_response :success
    contest = Contest.find_by!(slug: 'pending-contest')
    assert_equal '申請 🏆', contest.name
    assert_equal '説明 🎉', contest.description
    assert_equal 'approved', application.reload.status
    assert_equal contest.id, application.contest_id
    assert_equal @admin.id, application.reviewer_id
    assert_equal [@member.id, @writer.id].sort, contest.contest_admins.pluck(:user_id).sort
    assert @member.reload.writer?
  end

  test "approve uses contest defaults for an application with legacy rules" do
    application = create_application(standings_mode: 'icpc', penalty_time: 600)
    sign_in_as @admin

    post approve_v4_contest_application_url(application), as: :json

    assert_response :success
    contest = application.reload.contest
    assert_equal 'atcoder', contest.standings_mode
    assert_equal 0, contest.penalty_time
  end

  test "approve keeps the role of an applicant who is already a writer or admin" do
    application = create_application(user: @admin, slug: 'admin-contest')
    sign_in_as @admin

    post approve_v4_contest_application_url(application), as: :json

    assert_response :success
    assert @admin.reload.admin?
  end

  test "approve fails when the slug was taken in the meantime" do
    application = create_application
    Contest.create!(slug: application.slug, name: '先に作られた', start_at: 1.day.from_now, end_at: 2.days.from_now)
    sign_in_as @admin

    assert_no_difference -> { Contest.count } do
      post approve_v4_contest_application_url(application), as: :json
    end

    assert_response :unprocessable_content
    assert_equal 'pending', application.reload.status
    assert @member.reload.member?
  end

  test "approve is forbidden for non admins and twice for the same application" do
    application = create_application
    sign_in_as @member
    post approve_v4_contest_application_url(application), as: :json
    assert_response :forbidden

    sign_in_as @admin
    post approve_v4_contest_application_url(application), as: :json
    assert_response :success
    post approve_v4_contest_application_url(application), as: :json
    assert_response :forbidden
  end

  test "reject records the comment and notifies the applicant" do
    application = create_application
    sign_in_as @admin

    assert_enqueued_emails 1 do
      post reject_v4_contest_application_url(application), params: { comment: '日程を見直してください' }, as: :json
    end

    assert_response :success
    application.reload
    assert_equal 'rejected', application.status
    assert_equal '日程を見直してください', application.review_comment
    assert_not Contest.exists?(slug: application.slug)
  end

  test "the mails render" do
    application = create_application
    application.update!(review_comment: 'コメント')

    perform_enqueued_jobs do
      ContestApplicationMailer.submitted(application).deliver_later
      ContestApplicationMailer.approved(application).deliver_later
      ContestApplicationMailer.rejected(application).deliver_later
    end

    mails = ActionMailer::Base.deliveries.last(3)
    assert_equal [@admin.email], mails[0].to
    assert_equal [@member.email], mails[1].to
    assert_includes mails[1].body.to_s, 'コメント'
  end
end
