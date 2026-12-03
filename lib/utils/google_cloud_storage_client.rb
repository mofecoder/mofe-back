require 'google/cloud/storage'
require "logger"
require 'net/http'

module Utils::GoogleCloudStorageClient
  lgr = Logger.new $stderr
  lgr.level = Logger::INFO

  # Set the Google API Client logger
  Google::Apis.logger = lgr

  # 開発用: MOFE_GCS_ENDPOINT があれば、認証なしでそこ（fake-gcs-server など）につなぐ。
  # judge の worker と同じ GCS を見て、手元で提出からジャッジ・出力の表示まで確かめるため
  @emulator_endpoint = ENV['MOFE_GCS_ENDPOINT'].presence&.chomp('/')
  @storage = if @emulator_endpoint
    Google::Cloud::Storage.anonymous(endpoint: "#{@emulator_endpoint}/") # gem は末尾の / が要る
  else
    Google::Cloud::Storage.new(
      project_id: Rails.application.credentials.gcs[:project_id],
      credentials: {
          type: "service_account",
          private_key_id: Rails.application.credentials.gcs[:private_key_id],
          private_key: Rails.application.credentials.gcs[:private_key],
          client_email: Rails.application.credentials.gcs[:client_email],
          client_id: Rails.application.credentials.gcs[:client_id],
          auth_uri: "https://accounts.google.com/o/oauth2/auth",
          token_uri: "https://accounts.google.com/o/oauth2/token",
          auth_provider_x509_cert_url: "https://www.googleapis.com/oauth2/v1/certs",
          client_x509_cert_url: Rails.application.credentials.gcs[:client_x509_cert_url]
      }
    )
  end
  @source_bucket = @storage.bucket('cafecoder-submit-source')
  @testcase_bucket = @storage.bucket('cafecoder-testcase')
  # デバッグ提出の出力（judge の worker が書き、3日で消える）。起動時にバケットを確かめない
  @output_bucket = @storage.bucket(ENV.fetch('MOFE_GCS_OUTPUT_BUCKET', 'mofe-judge-output'), skip_lookup: true)

  def self.upload_source(file_name, file_content)
    create_file(@source_bucket, file_name, file_content)
    nil
  end

  # ソースを消す。無いオブジェクトは無視する
  def self.delete_source(file_name)
    @source_bucket.file(file_name)&.delete
    nil
  rescue Google::Cloud::NotFoundError
    nil
  end

  # ソースのサイズ（バイト）。無ければ nil
  # @return [Integer, nil]
  def self.source_size(file_name)
    @source_bucket.file(file_name)&.size
  rescue Google::Cloud::NotFoundError
    nil
  end

  # @return [StringIO]
  def self.get_source(file_name)
    file = @source_bucket.file(file_name)
    raise Google::Cloud::NotFoundError, 'Source object not found' if file.nil?

    file.download
  end

  def self.upload_input(uuid, name, input_data)
    create_file(@testcase_bucket, "#{uuid}/input/#{name}", input_data)
    nil
  end

  def self.upload_output(uuid, name, output_data)
    create_file(@testcase_bucket, "#{uuid}/output/#{name}", output_data)
    nil
  end

  def self.delete_testcase(uuid, name)
    @testcase_bucket.file("#{uuid}/input/#{name}").delete
    nil
  end

  # @return [String]
  def self.get_input(uuid, name)
    @testcase_bucket.file("#{uuid}/input/#{name}").download.read.force_encoding("UTF-8")
  end

  # @return [String]
  def self.get_output(uuid, name)
    @testcase_bucket.file("#{uuid}/output/#{name}").download.read.force_encoding("UTF-8")
  end

  # デバッグ提出の出力（バイトのまま）。無ければ nil
  # @return [String, nil]
  def self.get_judge_output(name)
    file = @output_bucket.file(name)
    file&.download&.string
  rescue Google::Cloud::NotFoundError
    nil
  end

  # gem の create_file は常に resumable upload で、2 回目のリクエスト先はサーバーが返す URL になる。
  # fake-gcs-server はそこに自分の external-url（デフォルトは http://0.0.0.0:4443）を返し、
  # app コンテナからはつながらないので、開発用の GCS には 1 回で済む uploadType=media で送る（worker と同じ）
  def self.create_file(bucket, name, content)
    return bucket.create_file(StringIO.new(content), name) if @emulator_endpoint.nil?

    uri = URI("#{@emulator_endpoint}/upload/storage/v1/b/#{bucket.name}/o")
    uri.query = URI.encode_www_form(uploadType: 'media', name: name)
    res = Net::HTTP.post(uri, content, 'Content-Type' => 'application/octet-stream')
    raise Google::Cloud::Error, "GCS へのアップロードに失敗しました: #{res.code} #{res.body}" unless res.is_a?(Net::HTTPSuccess)
  end
  private_class_method :create_file
end
