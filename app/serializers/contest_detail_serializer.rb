class ContestDetailSerializer < ContestSerializer
  attributes :description, :penalty_time, :tasks, :is_writer_or_tester, :registered, :editorial,
             :written_tasks, :is_admin, :standings_mode, :registration_restriction, :allow_open_registration,
             :allow_team_registration, :freeze_minutes, :unfreeze_at, :frozen, :has_editorials

  def tasks
    return nil if @instance_options[:include_tasks].nil?
    ActiveModel::Serializer::CollectionSerializer.new(
        @instance_options[:include_tasks],
        serializer: ContestTaskSerializer,
        accepted: @instance_options[:accepted]
    )
  end

  def is_writer_or_tester
    object.writer_or_tester?(@instance_options[:user])
  end

  def registered
    @instance_options[:registered] || nil
  end

  def editorial
    if @instance_options[:show_editorial]
      object.editorial_url
    else
      nil
    end
  end

  def written_tasks
    @instance_options[:written]
  end

  def is_admin
    return false if @instance_options[:user].nil?
    return true if @instance_options[:user].admin?
    @instance_options[:user].contest_admin?(object.id)
  end

  def frozen
    object.frozen?
  end

  def has_editorials
    return false unless @instance_options[:show_editorial]

    object.editorial_url.present? || object.problems.where.not(editorial: [nil, '']).exists?
  end

  def registration_restriction
    object.closed_password.present?
  end
end
