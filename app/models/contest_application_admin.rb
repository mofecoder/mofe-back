class ContestApplicationAdmin < ApplicationRecord
  belongs_to :contest_application
  belongs_to :user
end
