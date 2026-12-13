require 'test_helper'

class V4::StandingsBansControllerTest < ActionDispatch::IntegrationTest
  def setup
    @contest = contests(:active_contest)
    @member = users(:member_user)
    @admin = users(:writer_user)
    @contest.contest_admins.create!(user: @admin)
    @headers = @admin.create_new_auth_token
    @path = v4_contest_standings_bans_path(@contest)
  end

  test "ban, list, remove and ban again without changing team registrations" do
    team = @contest.team_registrations.create!(name: 'team')
    team.team_registration_users.create!(user: @member)
    post @path, params: { user_name: @member.name }, headers: @headers
    assert_response :created
    ban = @contest.standings_bans.sole
    assert_equal @admin, ban.created_by

    get @path, headers: @headers
    assert_response :success
    row = response.parsed_body.sole
    assert_equal ban.id, row['id']
    assert_equal @member.name, row['user_name']
    assert_equal team.name, row['team_name']
    assert row['created_at'].present?

    post @path, params: { user_name: @member.name }, headers: @headers
    assert_response :unprocessable_content
    delete "#{@path}/#{ban.id}", headers: @headers
    assert_response :no_content
    assert_empty @contest.standings_bans.reload
    post @path, params: { user_name: @member.name }, headers: @headers
    assert_response :created
  end

  test "unknown users and unregistered admins are rejected" do
    post @path, headers: @headers
    assert_response :not_found
    post @path, params: { user_name: 'missing' }, headers: @headers
    assert_response :not_found
    post @path, params: { user_name: @admin.name }, headers: @headers
    assert_response :unprocessable_content
    assert_empty @contest.standings_bans
  end

  test "a participant cannot list, create or remove bans" do
    @contest.registrations.create!(user: @member)
    headers = @member.create_new_auth_token
    get @path, headers: headers
    assert_response :forbidden
    post @path, params: { user_name: @member.name }, headers: headers
    assert_response :forbidden
    delete "#{@path}/1", headers: headers
    assert_response :forbidden
  end

  test "a ban is scoped to its contest" do
    other = contests(:ended_contest)
    other.registrations.create!(user: @member)
    ban = other.standings_bans.create!(user: @member, created_by: users(:admin_user))
    delete "#{@path}/#{ban.id}", headers: @headers
    assert_response :not_found
    assert StandingsBan.exists?(ban.id)
  end

  test "an individual ban applies to the participant, public and admin standings" do
    @contest.registrations.create!(user: @member)
    @contest.update!(end_at: 1.hour.from_now, freeze_minutes: 90)
    path = api_contest_standings_path(@contest)
    participant = @member.create_new_auth_token
    get path, headers: participant
    assert_equal 1, response.parsed_body['standings'].size

    post @path, params: { user_name: @member.name }, headers: @headers
    assert_response :created
    get @path, headers: @headers
    assert_nil response.parsed_body.sole.fetch('team_name')
    [participant, {}, @headers].each do |headers|
      get path, headers: headers
      assert_response :success
      assert_empty response.parsed_body['standings']
    end
    assert @contest.registered?(@member)
    assert Submission.exists?(submissions(:member_submission).id)
  end
end
