# frozen_string_literal: true

require 'test_helper'

class CodeTestTest < ActiveSupport::TestCase
  def build(**attrs)
    CodeTest.new(user: users(:member_user), contest: contests(:active_contest), lang: 'cpp23',
                 path: CodeTest.make_path, status: 'WJ', **attrs)
  end

  test "standard_in は 100,000 文字まで" do
    assert build(standard_in: 'a' * CodeTest::MAX_STDIN_CHARS).valid?
    assert_not build(standard_in: 'a' * (CodeTest::MAX_STDIN_CHARS + 1)).valid?
    # 文字数で数える（マルチバイトでも 100,000 文字まで）
    assert build(standard_in: 'あ' * CodeTest::MAX_STDIN_CHARS).valid?
  end

  test "source_size は 1 バイト以上で上限まで。NULL (不明) は許す" do
    assert build(source_size: nil).valid?
    assert build(source_size: 1).valid?
    assert build(source_size: Limits::MAX_SOURCE_BYTES).valid?
    assert_not build(source_size: 0).valid?
    assert_not build(source_size: Limits::MAX_SOURCE_BYTES + 1).valid?
  end

  test "contest は無くてもよい" do
    assert build(contest: nil).valid?
  end

  test "path は code_test_sources/ に置く" do
    assert_match %r{\Acode_test_sources/[0-9a-f-]{36}\z}, CodeTest.make_path
  end

  test "pending は WJ / CP / WIP" do
    code_test = build
    code_test.save!
    %w[WJ CP WIP].each do |status|
      code_test.update!(status: status)
      assert_includes CodeTest.pending, code_test, status
      assert code_test.pending?
    end
    code_test.update!(status: 'OK')
    assert_not_includes CodeTest.pending, code_test
    assert_not code_test.pending?
  end

  test "expired は 7 日より古い行" do
    old = build.tap { |c| c.save! }
    old.update_columns(created_at: 8.days.ago)
    recent = build.tap { |c| c.save! }
    recent.update_columns(created_at: 6.days.ago)

    assert_includes CodeTest.expired, old
    assert_not_includes CodeTest.expired, recent
  end
end
