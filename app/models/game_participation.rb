class GameParticipation < ApplicationRecord
  belongs_to :game
  belongs_to :player
  belongs_to :role, foreign_key: :role_code, primary_key: :code, optional: true

  # The participations whose team won their game: the SQL twin of #won?, for aggregations. Needs `games` joined. An Arel
  # node, so loading the class quotes nothing and needs no database connection.
  WON = Game::WINNING_TEAMS.keys.map { |result|
    Game.arel_table[:result].eq(result).and(arel_table[:role_code].in(Game.winning_role_codes(result)))
  }.reduce(:or)

  scope :won, -> { joins(:game).where(WON) }

  enum :status, { alive: 0, killed_by_mafia: 1, voted_out: 2, banned: 3 }, default: :alive

  normalizes :role_code, with: ->(v) { v.presence }
  # The protocol form posts one select per seat, blanks included, as strings.
  normalizes :best_move_seats, with: lambda { |seats|
    Array(seats).compact_blank.map { |seat| Integer(seat.to_s, 10, exception: false) || seat }.presence
  }

  validates :game, :player, presence: true
  validates :player_id, uniqueness: { scope: :game_id }
  validates :plus, numericality: true, allow_nil: true
  # The minus is subtracted from the total, so a negative one would add points.
  validates :minus, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :best_move, numericality: true, allow_nil: true
  validates :seat, numericality: { in: 1..10, only_integer: true }, allow_nil: true
  validates :seat, uniqueness: { scope: :game_id }, allow_nil: true
  validates :best_move_seats, best_move_seats: { excluding: :seat }
  # The role code is a foreign key, so an unknown one would fail the save in the database: an admin may remove a role
  # while a judge has the protocol open. A stored code is known, so only a changed one is looked up.
  validate :role_code_names_a_role, if: :will_save_change_to_role_code?

  def total
    (plus || 0) - (minus || 0) + (best_move || 0)
  end

  def result
    return nil if game.in_progress? || role_code.blank?
    return "draw" if game.draw?

    won? ? "win" : "lose"
  end

  def won?
    Game.winning_role?(game.result, role_code)
  end

  private

  def role_code_names_a_role
    errors.add(:role_code, :unknown_role) if role_code && role.nil?
  end
end
