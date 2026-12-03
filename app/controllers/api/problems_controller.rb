class Api::ProblemsController < Api::ApplicationController
  before_action :authenticate_user!

  # GET /problems
  def index
    authorize [:api, Problem]

    problems = policy_scope([:api, Problem])
    tested_ids = []
    if flag_param?(:include_tested)
      tested_ids = current_user.tester_relations.where(approved: true).pluck(:problem_id)
      problems = problems.or(Problem.where(id: tested_ids)) unless current_user.admin?
    end

    render json: problems.includes(:writer_user, :contest).order(id: :desc), tested_ids: tested_ids.to_set
  end

  # GET /problems/1
  def show
    problem = Problem.includes(:testers).find(params[:id])
    authorize [:api, problem]

    render json: problem, serializer: ProblemDetailSerializer
  end

  # POST /problems
  def create
    authorize [:api, Problem]

    ActiveRecord::Base.transaction do
      @problem = Problem.new(problem_params)
      @problem.uuid = SecureRandom.uuid
      @problem.writer_user_id = current_user.id
      @problem.checker_path = 'checker_sources/wcmp.cpp'
      @problem.submission_limit_1 = 5
      @problem.submission_limit_2 = 60

      if @problem.save
        render json: @problem, serializer: ProblemDetailSerializer, status: :created
      else
        render_validation_error(@problem, status: :unprocessable_entity)
      end
    end
  end

  # PATCH/PUT /problems/1
  def update
    problem = Problem.find(params[:id])
    authorize [:api, problem]

    if problem.update(problem_edit_params)
      render json: problem, serializer: ProblemDetailSerializer
    else
      render_validation_error(problem, status: :unprocessable_entity)
    end
  end

  def download_checker
    problem = Problem.find(params[:problem_id])
    authorize [:api, problem], :download_checker?

    checker_data = Utils::GoogleCloudStorageClient.get_source(problem.checker_path).read

    send_data(checker_data, type: 'text/x-c')
  rescue Google::Cloud::NotFoundError
    render_404
  end

  def update_checker
    problem = Problem.find(params[:problem_id])
    authorize [:api, problem], :update_checker?

    if params[:type].nil?
      file_path = "./tmp/#{SecureRandom.uuid}.zip"
      # @type [ActionDispatch::Http::UploadedFile]
      file = params[:file]

      path = "checker_sources/#{problem.uuid}"

      Utils::GoogleCloudStorageClient::upload_source(path, file.read)

      FileUtils.rm_f file_path

      problem.checker_path = path
    else
      problem.checker_path = "checker_sources/#{params[:type]}"
    end

    problem.save
  end

  # GET /problems/1/interactor
  def download_interactor
    problem = Problem.find(params[:problem_id])
    authorize [:api, problem], :download_interactor?

    unless problem.interactor?
      render_404
      return
    end

    interactor_data = Utils::GoogleCloudStorageClient.get_source(problem.interactor_path).read

    send_data(interactor_data, type: 'text/x-c')
  rescue Google::Cloud::NotFoundError
    render_404
  end

  # POST /problems/1/interactor（multipart の file に interactor のソース）
  def update_interactor
    problem = Problem.find(params[:problem_id])
    authorize [:api, problem], :update_interactor?

    # @type [ActionDispatch::Http::UploadedFile, nil]
    file = params[:file]
    unless file.respond_to?(:read)
      render_api_error('ファイルを選択してください。', status: :unprocessable_content)
      return
    end

    path = "interactor_sources/#{problem.uuid}"
    Utils::GoogleCloudStorageClient::upload_source(path, file.read)
    problem.update!(interactor_path: path)

    head :no_content
  end

  private

  # Only allow a trusted parameter "white list" through.
  def problem_edit_params
    params.require(:problem)
          .permit(:name, :difficulty, :execution_time_limit, :statement,
                  :constraints, :partial_scores, :input_format, :output_format,
                  :submission_limit_1, :submission_limit_2, :tle_knockout, :judge_type, :editorial)
  end

  def problem_params
    params.require(:problem).permit(
      :name, :difficulty, :statement, :constraints, :partial_scores, :input_format, :output_format, :execution_time_limit
    )
  end
end
