# frozen_string_literal: true

require 'test_helper'

class V4::EditorialsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @contest = contests(:ended_contest)
    @problem = problems(:admin_problem)
    @problem.update_columns(editorial: '## 解説')
  end

  def fetch(contest = @contest)
    get v4_contest_editorials_url(contest_slug: contest.slug)
  end

  test "index returns the editorials of the problems that have one" do
    fetch

    assert_response :success
    editorials = JSON.parse(response.body)['editorials']
    assert_equal [@problem.slug], editorials.map { |e| e['slug'] }
    assert_equal '## 解説', editorials.first['editorial']
  end

  test "index omits the problems without an editorial" do
    @problem.update_columns(editorial: '')

    fetch

    assert_empty JSON.parse(response.body)['editorials']
  end

  test "index returns the editorial url of the contest" do
    @contest.update_columns(editorial_url: 'https://example.com/editorial')

    fetch

    assert_equal 'https://example.com/editorial', JSON.parse(response.body)['editorial_url']
  end

  test "index is closed while the contest is running" do
    fetch(contests(:active_contest))

    assert_response :forbidden
  end

  test "index is closed while the standings are frozen except for the admin" do
    @contest.update_columns(freeze_minutes: 60, unfreeze_at: nil)

    fetch
    assert_response :forbidden

    sign_in_as users(:admin_user)
    fetch
    assert_response :success
  end

  test "index is open again once the freeze is released" do
    @contest.update_columns(freeze_minutes: 60, unfreeze_at: Time.current)

    fetch

    assert_response :success
  end

  test "the contest admin can read the editorial during the contest" do
    sign_in_as users(:admin_user)

    fetch(contests(:active_contest))

    assert_response :success
  end
end
