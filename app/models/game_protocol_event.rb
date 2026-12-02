class GameProtocolEvent < ApplicationRecord
  # The version of the live protocol rules and of the events they write, the same number as
  # RULES_VERSION in machine.js; the conformance fixtures in spec/fixtures/live_protocol/conformance
  # carry it, so a bump on one side only fails CI.
  RULES_VERSION = 2
  KINDS = %w[
    roles deal speaker suspect red team check_request claim shown_check nominate nomination_cancelled note vote
    round_closed round_cancelled vote_skipped leaving_closed shot miss_shot don_check sheriff_check night_closed best_move
    will foul tech sanction_cancelled player_left player_restored game_finished
  ].freeze
  PHASES = %w[deal day night].freeze
  DELETABLE_FROM_MIDDLE = %w[suspect red team check_request claim shown_check note will best_move].freeze
  LEFT_REASONS = %w[killed voted removed].freeze
  FINISHED_RESULTS = %w[peace_victory mafia_victory draw].freeze
  SANCTIONS = %w[foul tech].freeze
  CHECK_RESULTS = { "don_check" => %w[sheriff not_sheriff], "sheriff_check" => %w[red black] }.freeze
  SEATS = (1..10)
  WILL_SEATS = %w[sheriff wheel].freeze
  WILL_LISTS = %w[red black].freeze
  CLAIM_ROLES = %w[sheriff don].freeze
  SHOWN_CHECK_RESULTS = %w[red black sheriff not_sheriff].freeze

  belongs_to :game

  ID_LENGTH = 64

  validates :client_id, presence: true, length: { maximum: ID_LENGTH }, uniqueness: { scope: :game_id }
  validates :action_id, presence: true, length: { maximum: ID_LENGTH }
  validates :position, numericality: { only_integer: true }, uniqueness: { scope: :game_id }
  validates :kind, inclusion: { in: KINDS }
  validates :phase, inclusion: { in: PHASES }
  validates :day_number, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :actor_seat, numericality: { only_integer: true, in: SEATS }, allow_nil: true
  validate :target_seats_are_seats
  validate :metadata_is_a_hash
  validate :outcome_is_complete
  validate :outcome_seats_are_taken

  # The last action can always be undone. Deleting from the middle replays the journal,
  # so only actions that later events do not depend on may go.
  def self.removable_group?(events)
    last_position = events.first.game.game_protocol_events.maximum(:position)
    events.any? { |event| event.position == last_position } || events.all?(&:deletable_from_middle?)
  end

  def deletable_from_middle?
    return true if DELETABLE_FROM_MIDDLE.include?(kind)

    kind == "nominate" && !game.game_protocol_events.exists?(kind: "vote", day_number:)
  end

  private

  def target_seats_are_seats
    return if target_seats.is_a?(Array) && target_seats.all? { |seat| seat.is_a?(Integer) && SEATS.cover?(seat) }

    errors.add(:target_seats, :invalid)
  end

  def metadata_is_a_hash
    errors.add(:metadata, :invalid) unless metadata.is_a?(Hash)
  end

  def outcome_is_complete
    return unless metadata.is_a?(Hash)

    case kind
    when "roles"
      errors.add(:metadata, :invalid) unless metadata["roles"].is_a?(Hash)
    when "player_left"
      errors.add(:metadata, :invalid) unless LEFT_REASONS.include?(metadata["reason"])
      errors.add(:target_seats, :blank) if target_seats.blank?
    when "player_restored"
      errors.add(:target_seats, :blank) if target_seats.blank?
    when "game_finished"
      errors.add(:metadata, :invalid) unless FINISHED_RESULTS.include?(metadata["result"])
    when *CHECK_RESULTS.keys
      check_has_result
    when *SANCTIONS, "sanction_cancelled"
      sanction_names_one_seat
    when "will"
      will_names_other_seats
    when "claim"
      claim_names_role
    when "shown_check"
      shown_check_names_one_seat
    end
  end

  # An outcome writes to the player on each seat it names, so every one of them must be taken in this game.
  def outcome_seats_are_taken
    return unless metadata.is_a?(Hash)

    case kind
    when "roles" then roles_name_taken_seats
    when "player_left", "player_restored" then seats_taken(:target_seats, target_seats)
    when "best_move" then best_move_by_taken_seat
    end
  end

  # Undoing the roles writes the previous roles back, so they are checked like the roles.
  def roles_name_taken_seats
    roles, previous = metadata.values_at("roles", "previous_roles")
    return unless roles.is_a?(Hash)
    return errors.add(:metadata, :invalid) unless previous.nil? || previous.is_a?(Hash)

    lists = [ roles, previous || {} ]
    codes = lists.flat_map(&:values).compact
    errors.add(:metadata, :invalid) unless codes.all?(String) && Role.where(code: codes).count == codes.uniq.size
    seats_taken(:metadata, lists.flat_map(&:keys))
  end

  def best_move_by_taken_seat
    return errors.add(:actor_seat, :blank) if actor_seat.nil?

    seats_taken(:actor_seat, [ actor_seat ])
  end

  def seats_taken(field, seats)
    return unless seats.is_a?(Array)

    errors.add(field, :not_seated) unless game.game_participations.where(seat: seats).count == seats.uniq.size
  end

  # A claim and a shown check belong to the player who made them, on the speech of the player
  # whose turn it was, the same player or another.
  def speech_move_names_seats
    errors.add(:actor_seat, :blank) if actor_seat.nil?
    speech_seat = metadata["speech_seat"]
    errors.add(:metadata, :invalid) unless speech_seat.is_a?(Integer) && SEATS.cover?(speech_seat)
  end

  # A claim is about the player who makes it, so it names no other seat.
  def claim_names_role
    speech_move_names_seats
    errors.add(:target_seats, :invalid) if target_seats.any?
    errors.add(:metadata, :invalid) unless CLAIM_ROLES.include?(metadata["role"])
  end

  # Each shown check is its own event: one seat, never the player's own, and the result shown for it.
  def shown_check_names_one_seat
    speech_move_names_seats
    errors.add(:target_seats, :invalid) unless target_seats.one?
    errors.add(:target_seats, :invalid) if target_seats.include?(actor_seat)
    errors.add(:metadata, :invalid) unless SHOWN_CHECK_RESULTS.include?(metadata["result"])
  end

  # A will names a seat each for the sheriff and the wheel and lists the red and black seats, never
  # the leaving player and never a seat both red and black. A will that names nobody needs its text.
  # Older wills are only text and have none of these parts. The leaving player is always known.
  def will_names_other_seats
    return errors.add(:actor_seat, :blank) if actor_seat.nil?

    red, black = metadata.values_at(*WILL_LISTS).map { |seats| seats || [] }
    return errors.add(:metadata, :invalid) unless red.is_a?(Array) && black.is_a?(Array)

    named = metadata.values_at(*WILL_SEATS).compact + red + black
    return errors.add(:text, :blank) if named.empty? && text.blank?

    errors.add(:metadata, :invalid) if red.intersect?(black) || !named.all? { |seat| will_seat?(seat) }
  end

  def will_seat?(seat)
    seat.is_a?(Integer) && SEATS.cover?(seat) && seat != actor_seat
  end

  # A sanction belongs to one player, and a cancellation says which sanction it takes back.
  def sanction_names_one_seat
    errors.add(:target_seats, :invalid) unless target_seats.size == 1
    errors.add(:metadata, :invalid) if kind == "sanction_cancelled" && !SANCTIONS.include?(metadata["sanction"])
  end

  # A check with a target shows its result to viewers, and a skipped check has none.
  def check_has_result
    allowed = target_seats.empty? ? [ nil ] : CHECK_RESULTS.fetch(kind)
    errors.add(:metadata, :invalid) unless allowed.include?(metadata["result"])
  end
end
