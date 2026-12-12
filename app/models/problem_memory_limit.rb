# frozen_string_literal: true

module ProblemMemoryLimit
  DEFAULT_MB = 1024
  LEGACY_ERROR = '1024 MB 以外の問題では旧ジャッジの言語を使えません。'

  class UnsupportedLegacySubmissions < StandardError
    attr_reader :count

    def initialize(count, message = LEGACY_ERROR)
      @count = count
      super(message)
    end
  end

  def self.editable?
    Rails.application.config.x.problem_memory_limit_editable && Language.mode != 'old'
  end

  def self.legacy_unsupported?(problem, lang)
    problem.execution_memory_limit != DEFAULT_MB && Language.legacy?(lang)
  end
end
