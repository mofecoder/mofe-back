# frozen_string_literal: true

class SubmissionSourceBlueprint < Blueprinter::Base
  identifier :id
  fields :lang, :status, :point, :created_at

  field :user, preload: :user do |submission|
    submission.user.name
  end

  field :source do |submission|
    Utils::GoogleCloudStorageClient.get_source(submission.path).read.force_encoding('UTF-8')
  end
end
