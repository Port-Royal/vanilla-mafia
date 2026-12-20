class Role < ApplicationRecord
  self.primary_key = :code

  # A role played in a game or set on a breakdown seat is part of that record, so it can't be deleted from under it.
  has_many :game_participations, foreign_key: :role_code, primary_key: :code, dependent: :restrict_with_error
  has_many :breakdown_seats, foreign_key: :role_code, primary_key: :code, dependent: :restrict_with_error

  validates :code, presence: true, uniqueness: true
  validates :name, presence: true
end
