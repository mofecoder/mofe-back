class StandingsBanBlueprint < Blueprinter::Base
  identifier :id
  field :created_at
  field(:user_name) { |ban| ban.user.name }
  field(:team_name) { |ban, options| options[:team_names][ban.user_id] }
end
