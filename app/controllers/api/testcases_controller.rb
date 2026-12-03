require 'zip'

class Api::TestcasesController < Api::ApplicationController
  before_action :authenticate_user!
  before_action :set_problem

  def index
    # @type [Array<TestcaseSet>]
    testcase_sets = @problem.testcase_sets.order(is_sample: :desc, name: :asc).to_a
    # @type [Array<Testcase>]
    testcases = @problem.testcases.order(:name).includes(:testcase_sets).to_a

    # @type [Hash<Hash>]
    tmp = {}

    testcases.each do |testcase|
      set = Set.new(testcase.testcase_sets.map(&:id))
      tmp[testcase.id] = []
      testcase_sets.each do |ts|
        tmp[testcase.id] << set.include?(ts.id)
      end
    end

    res = []
    indexed = testcases.index_by(&:id)

    tmp.each do |id, set|
      res << {
          id: id,
          name: indexed[id].name,
          testcase_sets: set
      }
    end

    testcase_sets.map! do |set|
      {
          id: set.id,
          name: set.name,
          aggregate_type: set.aggregate_type,
          is_sample: set.is_sample,
          points: set.points
      }
    end
    render json: {
        testcase_sets: testcase_sets,
        testcases: res
    }
  end

  def show
    render json: @problem.testcases.find(params[:id])
  end

  def create
    unless @problem.testcases.find_by(name: create_params[:name]).nil?
      render_api_error('この名前のテストケースはすでに存在します。', status: :bad_request)
      return
    end
    testcase = @problem.testcases.new(create_params)
    testcase.input_data = params[:testcase][:input]
    testcase.output_data = params[:testcase][:output]
    testcase.save!
    set = TestcaseSet.find_by(problem_id: @problem.id, name: 'all')
    TestcaseTestcaseSet.create(testcase_id: testcase.id, testcase_set_id: set.id)
    render status: :created
  end

  def destroy
    # @type [Testcase]
    testcase = @problem.testcases.find(params[:id])
    testcase.discard!
  end

  def delete_multiple
    # @type [Array<Integer>]
    ids = params[:testcases]
    @problem.testcases.where(id: ids).discard_all
  end

  def update
    # @type [Testcase]
    testcase = @problem.testcases.find(params[:id])
    testcase.update(create_params)
    input = params[:testcase][:input]
    output = params[:testcase][:output]
    if testcase.input || testcase.output
      testcase.input = input
      testcase.output = output
    end
    testcase.input_data = input
    testcase.output_data = output
    testcase.save!
  end

  # zip の中身が上限を超えている、または壊れているときに投げる
  class InvalidZip < StandardError
    attr_reader :status

    def initialize(message, status: :unprocessable_content)
      super(message)
      @status = status
    end
  end

  def upload
    # @type [ActionDispatch::Http::UploadedFile]
    file = params[:file]
    unless file.respond_to?(:tempfile)
      render_api_error('zipファイルが指定されていません。', status: :bad_request)
      return
    end
    if file.size > Limits::MAX_ZIP_BYTES
      render_api_error("zipファイルが大きすぎます。#{Limits::MAX_ZIP_BYTES / 1024 / 1024} MiB 以下にしてください。",
                       status: :content_too_large)
      return
    end

    begin
      inputs, outputs = extract_testcases(file.tempfile.path)
    rescue InvalidZip => e
      render_api_error(e.message, status: e.status)
      return
    rescue Zip::EntrySizeError
      render_api_error('zipファイルの中身のサイズが申告と合っていません。', status: :unprocessable_content)
      return
    rescue StandardError
      render_api_error('zipファイルの展開に失敗しました。', status: :unprocessable_content)
      return
    end

    # 共通するファイル名
    message = []
    common_filename = Set.new(inputs.keys & outputs.keys)
    unless common_filename.any?
      render_api_error('zipファイルの形式が正しくありません。', status: :bad_request)
      return
    end

    inputs.keys.each do |k|
      message << "'input/#{k}.txt' は、output ファイルが存在しないため無視されました。" unless common_filename.include? k
    end
    outputs.keys.each do |k|
      message << "'output/#{k}.txt' は、input ファイルが存在しないため無視されました。" unless common_filename.include? k
    end

    existing_testcase_names = Set.new(@problem.testcases.pluck(:name))
    all_testcase_set = @problem.testcase_sets.find_by!(name: 'all')

    ActiveRecord::Base.transaction do
      common_filename.each do |name|
        if existing_testcase_names.include?(name)
          if params.has_key?('overwrite')
            @problem.testcases.where(name: name).discard_all
          else
            message << "'#{name}.txt' は、同名のテストケースが既に存在するため無視されました。"
            next
          end
        end

        input = inputs[name].gsub(/\r\n|\r/, "\n")
        output = outputs[name].gsub(/\r\n|\r/, "\n")
        # @type [Testcase]
        testcase = @problem.testcases.create(name: name)
        testcase.input_data = input
        testcase.output_data = output
        testcase.testcase_testcase_sets.create(testcase_set_id: all_testcase_set.id)
      end
    end

    render json: {messages: message}
  end

  def change_state
    # @type [Testcase]
    testcase = @problem.testcases.find(params[:id])
    testcase_set_id = params[:testcase_set_id]
    @problem.testcase_sets.find(testcase_set_id)
    s = TestcaseTestcaseSet.find_by(testcase_id: testcase.id, testcase_set_id: testcase_set_id)

    if params[:state]
      return if s.present?
      testcase.testcase_testcase_sets.create(
          testcase_set_id: testcase_set_id
      )
    else
      return if s.nil?
      s.destroy!
    end
  end

  def change_state_multiple
    testcases = @problem.testcases.where(id: params[:testcase_ids])
    testcase_set_id = params[:testcase_set_id]
    @problem.testcase_sets.find(testcase_set_id)

    ActiveRecord::Base.transaction do
      testcases.each do |testcase|
        TestcaseTestcaseSet.find_or_create_by(
          testcase_id: testcase.id,
          testcase_set_id: testcase_set_id
        )
      end
    end
  end

  private

  def set_problem
    @problem = Problem.find(params[:problem_id])
    authorize [:api, @problem], :manage_testcases?
  end

  def create_params
    params.required(:testcase).permit(:name, :explanation)
  end

  # zip からテストケースの入出力を読む。zip bomb を避けるため、ファイルの数・申告サイズの合計・実際に読んだ量を制限する。
  # アップロードされたファイルは Rack の一時ファイルなので、コピーせずそのまま開く (消すのは Rack)。
  # @return [Array<Hash{String => String}>] [inputs, outputs]
  def extract_testcases(path)
    inputs = {}
    outputs = {}
    declared_total = 0
    read_total = 0

    Zip::File.open(path) do |zip|
      files = zip.entries.select { |entry| entry.ftype == :file }
      raise InvalidZip.new('zipファイルが空です。', status: :bad_request) if files.empty?
      if files.length > Limits::MAX_ZIP_ENTRIES
        raise InvalidZip, "zipファイルのファイル数が多すぎます。#{Limits::MAX_ZIP_ENTRIES} 個以下にしてください。"
      end

      declared_total = files.sum(&:size)
      if declared_total > Limits::MAX_ZIP_EXPANDED_BYTES
        raise InvalidZip, "zipファイルの展開後のサイズが大きすぎます。#{Limits::MAX_ZIP_EXPANDED_BYTES / 1024 / 1024} MiB 以下にしてください。"
      end

      files.each do |entry|
        match_input = %r{\Ainput/([\w_-]+)\.txt\z}.match(entry.name)
        match_output = %r{\Aoutput/([\w_-]+)\.txt\z}.match(entry.name)
        next if match_input.nil? && match_output.nil?

        # 申告より大きい中身は、申告サイズ + 1 バイトまでで読むのをやめて弾く
        content = entry.get_input_stream { |stream| stream.read(entry.size + 1) }.to_s
        raise InvalidZip, 'zipファイルの中身のサイズが申告と合っていません。' if content.bytesize > entry.size

        read_total += content.bytesize
        raise InvalidZip, 'zipファイルの展開後のサイズが大きすぎます。' if read_total > Limits::MAX_ZIP_EXPANDED_BYTES

        if match_input
          inputs[match_input[1].gsub(/-/, '_')] = content
        else
          outputs[match_output[1].gsub(/-/, '_')] = content
        end
      end
    end

    [inputs, outputs]
  end
end
