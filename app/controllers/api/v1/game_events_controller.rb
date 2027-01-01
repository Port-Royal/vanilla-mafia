# The journal of a game, ordered by position, and appending to it. The ETag follows only what a client compares
# journals by: the rules version, the result, the number of finishes and the client ids in order. A finish and a reset in
# the form change only the number, and a client needs the new one to finish the game. An undo followed by a new event
# keeps the event count and the last position, so neither may be part of it; events are never edited, so their ids
# and order are enough. The ids go in as JSON: the cache key joins array items with '/', and a client id may hold one.
class Api::V1::GameEventsController < Api::V1::BaseController
  include Api::V1::JournalWrites
  include ProtocolJournalBatch

  rescue_from(ProtocolJournalBatch::Invalid) { |error| render_error(:unprocessable_content, "batch_invalid", error.message) }
  rescue_from(ProtocolJournalBatch::TooLarge) do |error|
    render_error(:unprocessable_content, "batch_too_large", error.message, { limit: ProtocolJournalBatch::MAX_SIZE })
  end

  skip_around_action :write_in_english, only: :index
  skip_before_action :require_rules_version!, only: :index
  before_action :check_finishes_count!, only: :create

  def index
    events = @game.readable_journal.to_a
    return unless stale?(etag: [ GameProtocolEvent::RULES_VERSION, @game.result, @game.finishes_count, events.map(&:client_id).to_json ])

    render json: { rules_version: GameProtocolEvent::RULES_VERSION, result: @game.result, finishes_count: @game.finishes_count,
                   events: events.map { |event| event_json(event) } }
  end

  # A batch is atomic and kept in order; every distinct client id of it is answered as saved, the ones the game
  # already knew included.
  def create
    render json: { saved: journal(finishes_count:).write(journal_batch) }
  end

  private

  # Optional: older clients do not send it. Like the rules version, the number may come as text.
  def check_finishes_count!
    return if params[:finishes_count].nil? || finishes_count

    render_error(:unprocessable_content, "invalid_parameter", "Invalid finishes_count", { parameter: "finishes_count" })
  end

  def finishes_count
    digits = params[:finishes_count].to_s[/\A\d+\z/]
    digits.to_i if digits
  end

  def event_json(event)
    event.slice(:position, :client_id, :action_id, :kind, :phase, :day_number, :actor_seat, :target_seats, :text, :metadata)
         .merge(created_at: event.created_at.utc.iso8601(3))
  end
end
