# frozen_string_literal: true

require 'test_helper'

class DashboardPolicyTest < ActiveSupport::TestCase
  test "未ログインは NotAuthorizedError" do
    assert_raises(Pundit::NotAuthorizedError) { DashboardPolicy.new(nil, :dashboard) }
  end

  test "show? は admin だけ" do
    assert DashboardPolicy.new(users(:admin_user), :dashboard).show?
    refute DashboardPolicy.new(users(:writer_user), :dashboard).show?
    refute DashboardPolicy.new(users(:member_user), :dashboard).show?
  end
end
