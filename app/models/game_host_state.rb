# What the host is doing in a game, as MafHost last reported it: the phase, the timer and whose speech it is. The
# overlay shows it; it is not part of the journal and has no effect on the game record. A game keeps one, the last
# accepted, with the token that sent it (only the API reports a host state): states of one token are ordered by their
# `sent_at`, the sender's clock.
# Everything of it goes to the public overlay, so the timer holds exactly the contract's keys and nothing else.
# Contract: "Host state" in docs/superpowers/specs/2026-12-02-mafhost-api-design.md
class GameHostState < ApplicationRecord
  PHASES = %w[deal day night pause].freeze
  TIMER_KEYS = %w[mode remaining_ms total_ms running].freeze
  MODE_MAX_LENGTH = 32

  belongs_to :game
  belongs_to :api_token, optional: true

  validates :phase, inclusion: { in: PHASES }
  validates :speaker_seat, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 10 }, allow_nil: true
  validates :sent_at, :received_at, presence: true
  validate :timer_shape

  # Whether `sender` (GameWriter::Sender) is the token that sent this state.
  def sent_by?(sender)
    !sender.api_token.nil? && sender.api_token.id == api_token_id
  end

  # A state this one already covers: the same writer's, sent no later. A late retry must not roll the overlay back.
  def repeated_by?(sender, sent_at)
    sent_by?(sender) && !sent_at.nil? && sent_at <= self.sent_at
  end

  # What viewers get: no time of either clock, the overlay ticks on its own.
  def public_payload
    { phase:, timer:, speaker_seat: }
  end

  # Rendered as JSON, the times are UTC with milliseconds, as everywhere in the API.
  def as_api
    public_payload.merge(sent_at:, received_at:)
  end

  # The overlay page counts the timer down from when the server received the state, on its own clock.
  def overlay_payload(now)
    public_payload.merge(age_ms: ((now - received_at) * 1000).round)
  end

  private

  def timer_shape
    return if timer.nil?

    errors.add(:timer) unless timer.is_a?(Hash) && timer.keys.sort == TIMER_KEYS.sort && timer_values_valid?
  end

  def timer_values_valid?
    mode, remaining, total, running = timer.values_at(*TIMER_KEYS)
    mode.is_a?(String) && !mode.empty? && mode.length <= MODE_MAX_LENGTH &&
      total.is_a?(Integer) && total.positive? && remaining.is_a?(Integer) && remaining.between?(0, total) &&
      [ true, false ].include?(running)
  end
end
