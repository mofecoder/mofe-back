class SubmissionDetailSerializer < SubmissionSerializer
  attributes :compile_error, :source, :sample_count, :testcase_results, :testcase_sets, :skipped_testcases

  def source
    Utils::GoogleCloudStorageClient::get_source(object.path).read.force_encoding("UTF-8")
  end

  def sample_count
    @instance_options[:samples]&.length
  end

  def testcase_results
    completed = @instance_options[:result_count] || 0
    all = @instance_options[:testcase_count]
    # TLE ノックアウトで終えた提出は、件数が足りなくても結果を返す
    if (completed != all && !@instance_options[:tle_knockout_finished]) || @instance_options[:hide_results] || @instance_options[:in_contest]
      []
    else
      CollectionSerializer.new(
          object.testcase_results,
          serializer: TestcaseResultSerializer,
          admin: @instance_options[:admin],
          output_streams: @instance_options[:output_streams]
      )
    end
  end

  def testcase_sets
    @instance_options[:testcase_sets]
  end

  # TLE ノックアウトで飛ばしたテストケースの名前（コンテスト中の参加者には返さない）
  def skipped_testcases
    @instance_options[:skipped_testcases] || []
  end

  attribute :permission do
    @instance_options[:permission]
  end

  class SetSerializer < ActiveModel::Serializer
    attributes :name, :score, :point, :testcases, :results

  end
end
