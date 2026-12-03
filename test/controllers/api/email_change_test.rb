# frozen_string_literal: true

require 'test_helper'

# メールアドレスの変更は、新しいアドレスの確認が済むまで保留する
class Api::EmailChangeTest < ActionDispatch::IntegrationTest
  def setup
    @user = users(:member_user)
    @headers = sign_in_via_api(@user)
    ActionMailer::Base.deliveries.clear
  end

  def request_change(email: 'changed@example.com', current_password: 'password')
    put api_user_registration_url, params: { email: email, current_password: current_password }, headers: @headers
  end

  def confirmation_link
    ActionMailer::Base.deliveries.find { |m| m.to == ['changed@example.com'] }
                      .body.to_s[%r{http://[^"\s<]+/api/auth/confirmation\?[^"\s<]+}]
                      .gsub('&amp;', '&')
  end

  test "changing the email keeps the old one until the new one is confirmed" do
    original = @user.email
    request_change

    assert_response :success
    @user.reload
    assert_equal original, @user.email
    assert_equal 'changed@example.com', @user.unconfirmed_email
  end

  test "the confirmation mail goes to the new address" do
    request_change

    mail = ActionMailer::Base.deliveries.find { |m| m.to == ['changed@example.com'] }
    assert_not_nil mail
    assert_includes mail.body.to_s, '/api/auth/confirmation?confirmation_token='
  end

  test "opening the confirmation link switches the email and uid" do
    request_change
    link = confirmation_link

    get link
    assert_response :redirect
    assert_match %r{\A#{Regexp.escape(Rails.configuration.x.frontend_url)}/auth/confirmed}, response.location
    assert_includes response.location, 'account_confirmation_success=true'

    @user.reload
    assert_equal 'changed@example.com', @user.email
    assert_equal 'changed@example.com', @user.uid
    assert_nil @user.unconfirmed_email
  end

  test "the old address gets a notification once the change is confirmed" do
    original = @user.email
    request_change
    get confirmation_link

    assert(ActionMailer::Base.deliveries.any? { |m| m.to == [original] })
  end

  test "the confirmation link ignores a redirect_url outside the whitelist" do
    request_change
    link = confirmation_link.sub(/redirect_url=[^&]*/, 'redirect_url=https%3A%2F%2Fevil.example.com%2F')

    get link
    assert_response :redirect
    assert_no_match(/evil\.example\.com/, response.location)
    assert_match %r{\A#{Regexp.escape(Rails.configuration.x.frontend_url)}/auth/confirmed}, response.location
  end

  test "an invalid confirmation token does not change the email" do
    request_change

    get api_user_confirmation_url(confirmation_token: 'invalid')
    assert_response :redirect
    assert_includes response.location, 'account_confirmation_success=false'
    assert_not_equal 'changed@example.com', @user.reload.email
  end

  test "the email of another user cannot be taken" do
    request_change(email: users(:writer_user).email)

    assert_response :unprocessable_entity
    assert_nil @user.reload.unconfirmed_email
  end

  test "changing the password sends a notification" do
    put api_user_registration_url,
        params: { current_password: 'password', password: 'newpassword1', password_confirmation: 'newpassword1' },
        headers: @headers

    assert_response :success
    assert(ActionMailer::Base.deliveries.any? { |m| m.to == [@user.email] })
  end

  test "signing up with a taken email is rejected" do
    post api_user_registration_url,
         params: { email: @user.email, name: 'new_user', password: 'password1', password_confirmation: 'password1' }

    assert_response :unprocessable_entity
  end

  test "signing up does not need a confirmation" do
    post api_user_registration_url,
         params: { email: 'new@example.com', name: 'new_user', password: 'password1', password_confirmation: 'password1' }

    assert_response :success
    assert User.find_by!(email: 'new@example.com').confirmed?
    assert_empty ActionMailer::Base.deliveries
  end
end
