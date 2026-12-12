module ProblemParameters
  private

  def permit_problem_parameters(attributes, *additional_fields)
    permitted = attributes.except(:execution_memory_limit).permit(
      :name, :difficulty, :statement, :constraints, :partial_scores,
      :input_format, :output_format, :execution_time_limit, *additional_fields
    )

    # 配列やオブジェクトも省略扱いにせず、モデルで不正値として扱う。
    if attributes.key?(:execution_memory_limit)
      value = attributes[:execution_memory_limit]
      permitted[:execution_memory_limit] = value.is_a?(Integer) || value.is_a?(String) ? value : nil
    end
    permitted
  end
end
