class ProblemSerializer < UnsetProblemSerializer
  attributes :contest, :tester

  def tester
    return false unless instance_options[:tested_ids]&.include?(object.id)

    object.writer_user_id != scope&.id
  end

  def contest
    return nil if object.contest_id.nil?
    {
        name: object.contest.name,
        slug: object.contest.slug
    }
  end
end
