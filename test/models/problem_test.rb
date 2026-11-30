require 'test_helper'

class ProblemTest < ActiveSupport::TestCase
  # --- tle_knockout_enabled? ---
  # NULL（既定）なら、すべてのテストケースセットが all のとき使える（worker の knockout::enabled と同じ）

  def problem_with_sets(*aggregate_types)
    problem = problems(:standalone_problem)
    aggregate_types.each_with_index do |type, i|
      problem.testcase_sets.create!(name: "set_#{i}", points: 0, is_sample: false, aggregate_type: type)
    end
    problem
  end

  test "tle_knockout_enabled? is true without testcase sets" do
    problem = problems(:standalone_problem)
    assert_empty problem.testcase_sets
    assert problem.tle_knockout_enabled?
  end

  test "tle_knockout_enabled? is true when every set is all" do
    assert problem_with_sets(:all, :all).tle_knockout_enabled?
  end

  %w[sum max min].each do |type|
    test "tle_knockout_enabled? is false with a #{type} set" do
      assert_not problem_with_sets(:all, type).reload.tle_knockout_enabled?
    end
  end

  test "tle_knockout_enabled? ignores discarded sets" do
    problem = problem_with_sets(:all, :sum)
    problem.testcase_sets.find_by!(aggregate_type: :sum).discard!
    assert problem.reload.tle_knockout_enabled?
  end

  test "tle_knockout_enabled? prefers the explicit value" do
    problem = problem_with_sets(:sum)
    problem.update!(tle_knockout: true)
    assert problem.reload.tle_knockout_enabled?

    problem = problem_with_sets(:all)
    problem.update!(tle_knockout: false)
    assert_not problem.reload.tle_knockout_enabled?
  end
end
