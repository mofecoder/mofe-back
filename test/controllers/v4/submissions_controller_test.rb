# frozen_string_literal: true

require 'test_helper'

class V4::SubmissionsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @member = users(:member_user)
    @writer = users(:writer_user)
    @admin = users(:admin_user)
    @submission = submissions(:member_submission)
  end

  def stub_source(source = "int main() {}\n")
    client = Utils::GoogleCloudStorageClient
    original = client.method(:get_source)
    client.define_singleton_method(:get_source, ->(_path) { StringIO.new(source) })
    yield
  ensure
    client.define_singleton_method(:get_source, original)
  end

  def fetch_source(submission = @submission, source: "int main() {}\n")
    stub_source(source) { get source_v4_submission_url(submission) }
  end

  test "source is returned to the owner" do
    sign_in_as @member

    fetch_source

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "int main() {}\n", body['source']
    assert_equal 'cpp', body['lang']
    assert_equal @member.name, body['user']
  end

  test "source is returned to the writer of the problem" do
    sign_in_as @writer

    fetch_source

    assert_response :success
  end

  test "source is hidden from other users and anonymous during the contest" do
    fetch_source
    assert_response :forbidden

    other = User.create!(name: 'other_user', email: 'other@example.com', password: 'password',
                         password_confirmation: 'password', provider: 'email', uid: 'other@example.com',
                         confirmed_at: Time.current)
    sign_in_as other
    fetch_source
    assert_response :forbidden
  end

  def public_submission_of_ended_contest
    Submission.create!(user: @member, problem: problems(:admin_problem), path: '/submissions/9',
                       status: 'AC', point: 100, lang: 'cpp', public: true)
  end

  test "source of a public submission is open after the contest" do
    fetch_source(public_submission_of_ended_contest)

    assert_response :success
  end

  test "source is closed while the standings are frozen" do
    submission = public_submission_of_ended_contest
    contests(:ended_contest).update_columns(freeze_minutes: 60, unfreeze_at: nil)

    fetch_source(submission)

    assert_response :forbidden
  end

  test "source returns 404 when the problem has no contest" do
    @submission.problem.update_columns(contest_id: nil)
    sign_in_as @member

    get source_v4_submission_url(@submission)

    assert_response :not_found
  end

  test "source returns 404 when the problem is discarded" do
    @submission.problem.discard!
    sign_in_as @member

    get source_v4_submission_url(@submission)

    assert_response :not_found
  end

  test "source returns 404 when the source is gone" do
    sign_in_as @member
    client = Utils::GoogleCloudStorageClient
    original = client.method(:get_source)
    client.define_singleton_method(:get_source, ->(_path) { raise Google::Cloud::NotFoundError, 'gone' })

    get source_v4_submission_url(@submission)

    assert_response :not_found
  ensure
    client.define_singleton_method(:get_source, original)
  end
end
