# frozen_string_literal: true

require 'test_helper'

# PUT /api/auth (devise_token_auth のアカウント更新)
class Api::AccountUpdateTest < ActionDispatch::IntegrationTest
  def setup
    @user = users(:member_user)
  end

  test "update without current_password is rejected for password change" do
    headers = sign_in_via_api(@user)
    put api_user_registration_url, params: { password: 'newpassword1', password_confirmation: 'newpassword1' },
        headers: headers
    assert_response :unprocessable_entity
    assert @user.reload.valid_password?('password')
  end

  test "update without current_password is rejected for email change" do
    headers = sign_in_via_api(@user)
    original_email = @user.email
    put api_user_registration_url, params: { email: 'changed@example.com' }, headers: headers
    assert_response :unprocessable_entity
    assert_equal original_email, @user.reload.email
  end

  test "update with a wrong current_password is rejected" do
    headers = sign_in_via_api(@user)
    put api_user_registration_url,
        params: { current_password: 'wrong', password: 'newpassword1', password_confirmation: 'newpassword1' },
        headers: headers
    assert_response :unprocessable_entity
    assert @user.reload.valid_password?('password')
  end

  test "update with the current_password changes the password" do
    headers = sign_in_via_api(@user)
    put api_user_registration_url,
        params: { current_password: 'password', password: 'newpassword1', password_confirmation: 'newpassword1' },
        headers: headers
    assert_response :success
    assert @user.reload.valid_password?('newpassword1')
    data = JSON.parse(response.body).fetch('data')
    assert_equal false, data['manages_contests']
    assert_equal false, data['manages_problems']
  end

  test "update never changes name" do
    headers = sign_in_via_api(@user)
    original_name = @user.name
    put api_user_registration_url, params: { current_password: 'password', name: 'hijacked_name' }, headers: headers
    assert_equal original_name, @user.reload.name
  end

  test "update is rate limited" do
    headers = sign_in_via_api(@user)
    10.times do
      put api_user_registration_url, params: { current_password: 'wrong', password: 'newpassword1', password_confirmation: 'newpassword1' },
          headers: headers
      assert_response :unprocessable_entity
    end

    put api_user_registration_url, params: { current_password: 'password', password: 'newpassword1', password_confirmation: 'newpassword1' },
        headers: headers
    assert_response :too_many_requests
    assert_equal false, JSON.parse(response.body)['success']
    assert @user.reload.valid_password?('password')
  end
end
