# frozen_string_literal: true

class EditorialBlueprint < Blueprinter::Base
  identifier :slug
  fields :position, :name, :editorial
end
