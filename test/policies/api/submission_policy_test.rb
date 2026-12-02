# frozen_string_literal: true

require 'test_helper'

class Api::SubmissionPolicyTest < ActiveSupport::TestCase
  def setup
    @admin = users(:admin_user)
    @writer = users(:writer_user)
    @member = users(:member_user)
    @member_submission = submissions(:member_submission)  # member / writer_problem / public
    @writer_submission = submissions(:writer_submission)  # writer / writer_problem / 非公開
    @admin_problem = problems(:admin_problem)             # ended_contest
  end

  def create_user(name)
    User.create!(
      name: name, email: "#{name}@example.com",
      password: 'password', password_confirmation: 'password',
      provider: 'email', uid: "#{name}@example.com", role: 'member'
    )
  end

  def ended_contest_submission(public:)
    Submission.create!(
      user: @member, problem: @admin_problem, path: '/submissions/x',
      status: 'AC', point: 100, lang: 'cpp', public: public
    )
  end

  # --- 未ログイン ---

  test "does not raise for a nil user" do
    assert_nothing_raised do
      Api::SubmissionPolicy.new(nil, @member_submission).show?
      Api::SubmissionPolicy.new(nil, @member_submission).rejudge?
      Api::SubmissionPolicy.new(nil, @member_submission).toggle_published?
    end
  end

  # --- show? ---

  test "show? permits the submitter" do
    assert Api::SubmissionPolicy.new(@member, @member_submission).show?
  end

  test "show? denies a member looking at another user's private submission" do
    refute Api::SubmissionPolicy.new(@member, @writer_submission).show?
  end

  test "show? permits the problem writer and admins" do
    assert Api::SubmissionPolicy.new(@writer, @member_submission).show?
    assert Api::SubmissionPolicy.new(@admin, @member_submission).show?
  end

  test "show? permits a contest admin for another user's private submission" do
    user = create_user('show_contest_admin')
    ContestAdmin.create!(user: user, contest: @writer_submission.problem.contest)

    assert Api::SubmissionPolicy.new(user, @writer_submission).show?
  end

  test "show? denies anonymous users while the contest is running" do
    refute Api::SubmissionPolicy.new(nil, @member_submission).show?
  end

  test "show? permits anonymous users for a public submission once the contest has ended" do
    assert Api::SubmissionPolicy.new(nil, ended_contest_submission(public: true)).show?
  end

  test "show? denies anonymous users for a private submission even after the contest" do
    refute Api::SubmissionPolicy.new(nil, ended_contest_submission(public: false)).show?
  end

  # --- rejudge? ---

  test "rejudge? permits admins and the problem writer" do
    assert Api::SubmissionPolicy.new(@admin, @member_submission).rejudge?
    assert Api::SubmissionPolicy.new(@writer, @member_submission).rejudge?
  end

  test "rejudge? denies members and anonymous users" do
    refute Api::SubmissionPolicy.new(@member, @member_submission).rejudge?
    refute Api::SubmissionPolicy.new(nil, @member_submission).rejudge?
  end

  test "rejudge? denies an unapproved tester and permits an approved tester" do
    tester = create_user('rejudge_tester')
    relation = TesterRelation.create!(problem: @member_submission.problem, user: tester, approved: false)

    refute Api::SubmissionPolicy.new(tester, @member_submission).rejudge?

    relation.update!(approved: true)
    assert Api::SubmissionPolicy.new(tester, @member_submission.reload).rejudge?
  end

  test "rejudge_as_problem_member? permits the writer and approved testers only" do
    tester = create_user('rejudge_tester2')
    TesterRelation.create!(problem: @member_submission.problem, user: tester, approved: true)
    submission = Submission.find(@member_submission.id)

    assert Api::SubmissionPolicy.new(@writer, submission).rejudge_as_problem_member?
    assert Api::SubmissionPolicy.new(tester, submission).rejudge_as_problem_member?
    refute Api::SubmissionPolicy.new(@member, submission).rejudge_as_problem_member?
    refute Api::SubmissionPolicy.new(nil, submission).rejudge_as_problem_member?
  end

  # --- toggle_published? ---

  test "toggle_published? permits the problem writer and admins only" do
    assert Api::SubmissionPolicy.new(@writer, @member_submission).toggle_published?
    assert Api::SubmissionPolicy.new(@admin, @member_submission).toggle_published?
    refute Api::SubmissionPolicy.new(@member, @member_submission).toggle_published?
    refute Api::SubmissionPolicy.new(nil, @member_submission).toggle_published?
  end


  # --- チームメイト ---

  def create_team(contest, *users)
    team = TeamRegistration.create!(contest: contest, name: 'team_a', passphrase: 'pass')
    users.each { |u| team.team_registration_users.create!(user: u) }
    team
  end

  test "show? permits a teammate but not rejudge? / toggle_published?" do
    mate = create_user('mate')
    create_team(@writer_submission.problem.contest, mate, @writer)

    policy = Api::SubmissionPolicy.new(mate, @writer_submission)
    assert policy.show?
    refute policy.rejudge?
    refute policy.toggle_published?
  end

  test "show? denies a user in a different team" do
    other = create_user('other')
    create_team(@writer_submission.problem.contest, other)

    refute Api::SubmissionPolicy.new(other, @writer_submission).show?
  end

  test "show? does not treat a teammate as writer (admin_or_writer? stays false)" do
    mate = create_user('mate')
    create_team(@writer_submission.problem.contest, mate, @member)

    refute Api::ProblemPolicy.new(mate, @writer_submission.problem).admin_or_writer?
  end

  # --- output_streams（デバッグ提出の出力。S7b） ---

  ALL_STREAMS = %w[user_stdout user_stderr checker_stdout checker_stderr interactor_stdout interactor_stderr].freeze

  test "output_streams is empty for a normal submission even for the writer" do
    assert_empty Api::SubmissionPolicy.new(@writer, @writer_submission).output_streams
    assert_empty Api::SubmissionPolicy.new(@admin, @member_submission).output_streams
  end

  test "output_streams gives every stream of a debug submission to the writer and admins" do
    @member_submission.update_columns(output_capture: 'all')
    assert_equal ALL_STREAMS, Api::SubmissionPolicy.new(@writer, @member_submission).output_streams
    assert_equal ALL_STREAMS, Api::SubmissionPolicy.new(@admin, @member_submission).output_streams
  end

  test "output_streams gives nothing to the submitter who is not a writer, or to anonymous users" do
    @member_submission.update_columns(output_capture: 'all')
    assert_empty Api::SubmissionPolicy.new(@member, @member_submission).output_streams
    assert_empty Api::SubmissionPolicy.new(nil, @member_submission).output_streams
  end

  test "output_streams follows approved testers" do
    @writer_submission.update_columns(output_capture: 'all')
    tester = create_user('tester')
    relation = TesterRelation.create!(problem: @writer_submission.problem, tester_user_id: tester.id, approved: false)
    assert_empty Api::SubmissionPolicy.new(tester, @writer_submission.reload).output_streams
    relation.update!(approved: true)
    assert_equal ALL_STREAMS, Api::SubmissionPolicy.new(tester, @writer_submission.reload).output_streams
  end

  test "output_streams ignores unknown capture values" do
    @member_submission.update_columns(output_capture: 'user')
    assert_empty Api::SubmissionPolicy.new(@writer, @member_submission).output_streams
  end
end
