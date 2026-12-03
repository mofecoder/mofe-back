# frozen_string_literal: true

require 'test_helper'

class SubmissionTest < ActiveSupport::TestCase
  test "compile and internal errors do not finish by TLE knockout" do
    %w[CE IE].each do |status|
      submission = Submission.new(tle_knockout: true, status: status, judge_token: nil)

      refute submission.tle_knockout_finished?, status
    end
  end
end
