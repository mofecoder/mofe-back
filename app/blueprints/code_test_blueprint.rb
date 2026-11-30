# frozen_string_literal: true

# ソース（path）とジャッジの内部の列は返さない
class CodeTestBlueprint < Blueprinter::Base
  identifier :id
  fields :lang, :status, :standard_in, :standard_out, :standard_error, :stdout_size, :stderr_size,
         :compile_error, :exit_code, :execution_time, :execution_memory
  # render と render_as_hash (to_json) で形式が変わらないよう ISO 8601 に固定する
  field :created_at, datetime_format: ->(time) { time.iso8601(3) }
end
