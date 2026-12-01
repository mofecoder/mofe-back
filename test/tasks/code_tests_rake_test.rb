# frozen_string_literal: true

require 'test_helper'
require 'rake'

class CodeTestsRakeTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?('code_tests:cleanup')
    Rake::Task['code_tests:cleanup'].reenable
    Rake::Task['code_tests:backfill_source_size'].reenable
  end

  test "cleanup は 7 日より古い行とそのソースだけを消す" do
    old = code_tests(:member_code_test)
    old.update_columns(created_at: 8.days.ago)
    recent = CodeTest.create!(user: users(:member_user), lang: 'cpp23', path: CodeTest.make_path, status: 'WJ')

    deleted = []
    client = Utils::GoogleCloudStorageClient
    original = client.method(:delete_source)
    client.define_singleton_method(:delete_source) { |name| deleted << name }
    begin
      assert_output(/1 件削除しました/) { Rake::Task['code_tests:cleanup'].invoke }
    ensure
      client.define_singleton_method(:delete_source, original)
    end

    assert_equal [old.path], deleted
    assert_not CodeTest.exists?(old.id)
    assert CodeTest.exists?(recent.id)
  end

  test "backfill_source_size は source_size が無い行だけを GCS のサイズで埋める" do
    missing = code_tests(:member_code_test)
    known = CodeTest.create!(user: users(:member_user), lang: 'cpp23', path: CodeTest.make_path, status: 'OK',
                             source_size: 5)
    gone = CodeTest.create!(user: users(:member_user), lang: 'cpp23', path: CodeTest.make_path, status: 'OK')

    asked = []
    sizes = { missing.path => 123 }
    client = Utils::GoogleCloudStorageClient
    original = client.method(:source_size)
    client.define_singleton_method(:source_size) { |name| asked << name; sizes[name] }
    begin
      assert_output(/1 件埋めました（ソースが見つからないもの 1 件）/) do
        Rake::Task['code_tests:backfill_source_size'].invoke
      end
    ensure
      client.define_singleton_method(:source_size, original)
    end

    assert_equal [missing.path, gone.path].sort, asked.sort
    assert_equal 123, missing.reload.source_size
    assert_equal 5, known.reload.source_size
    assert_nil gone.reload.source_size
  end
end
