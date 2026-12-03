# frozen_string_literal: true

class ContestApplicationBlueprint < Blueprinter::Base
  identifier :id
  fields :name, :slug, :kind, :status, :start_at, :end_at, :created_at, :reviewed_at

  field :applicant, preload: :user do |application|
    application.user.name
  end

  view :detail do
    fields :description, :standings_mode, :penalty_time, :message, :review_comment

    field :admins, preload: { contest_application_admins: :user } do |application|
      application.contest_application_admins.map { |admin| admin.user.name }
    end

    field :contest_slug, preload: :contest do |application|
      application.contest&.slug
    end
  end
end
