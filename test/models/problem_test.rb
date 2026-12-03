require 'test_helper'

class ProblemTest < ActiveSupport::TestCase
  # --- tle_knockout_enabled? ---
  # NULL（デフォルト）なら、すべてのテストケースセットが all のとき使える（worker の knockout::enabled と同じ）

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

  # --- judge_type / interactor? ---

  test "judge_type defaults to batch" do
    assert_equal 'batch', Problem.new.judge_type
    assert_equal 'batch', problems(:writer_problem).judge_type
    assert_not problems(:writer_problem).interactive?
  end

  test "judge_type accepts batch and interactive only" do
    problem = problems(:writer_problem)
    %w[batch interactive].each do |type|
      problem.judge_type = type
      assert problem.valid?, type
    end
    problem.judge_type = 'interactive'
    assert problem.interactive?

    ['special', '', nil].each do |type|
      problem.judge_type = type
      assert_not problem.valid?, type.inspect
      assert problem.errors[:judge_type].present?
    end
  end

  test "interactor? treats nil and an empty string as missing" do
    problem = problems(:writer_problem)
    assert_nil problem.interactor_path
    assert_not problem.interactor?
    problem.interactor_path = ''
    assert_not problem.interactor?
    problem.interactor_path = 'interactor_sources/abc'
    assert problem.interactor?
  end

  test "editorial is limited in length" do
    problem = problems(:writer_problem)
    problem.editorial = 'a' * Limits::MAX_EDITORIAL_CHARS
    assert problem.valid?
    problem.editorial = 'a' * (Limits::MAX_EDITORIAL_CHARS + 1)
    assert_not problem.valid?
  end
end
