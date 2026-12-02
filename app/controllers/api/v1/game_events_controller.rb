# The journal of a game, ordered by position, and appending to it. The ETag follows only what a client compares
# journals by: the rules version, the result and the client ids in order. An undo followed by a new event keeps the
# count and the last position, so neither may be part of it; events are never edited, so their ids and order are enough.
# The ids go in as JSON: the cache key joins array items with '/', and a client id may hold one.
class Api::V1::GameEventsController < Api::V1::BaseController
  MAX_BATCH = 500

  include Api::V1::JournalWrites

  skip_around_action :write_in_english, only: :index
  skip_before_action :require_rules_version!, only: :index

  def index
    events = @game.game_protocol_events.order(:position).to_a
    return unless stale?(etag: [ GameProtocolEvent::RULES_VERSION, @game.result, events.map(&:client_id).to_json ])

    render json: { rules_version: GameProtocolEvent::RULES_VERSION, result: @game.result, events: events.map { |event| event_json(event) } }
  end

  # A batch is atomic and kept in order; every distinct client id of it is answered as saved, the ones the game
  # already knew included.
  def create
    return render_error(:unprocessable_content, "batch_invalid", "events must be an array") unless params[:events].nil? || params[:events].is_a?(Array)

    events = params.permit(events: ProtocolJournalService::EVENT_FIELDS).fetch(:events, [])
    return render_error(:unprocessable_content, "batch_too_large", "A batch holds at most #{MAX_BATCH} events", { limit: MAX_BATCH }) if events.size > MAX_BATCH

    render json: { saved: journal.write(events) }
  end

  private

  def event_json(event)
    event.slice(:position, :client_id, :action_id, :kind, :phase, :day_number, :actor_seat, :target_seats, :text, :metadata)
         .merge(created_at: event.created_at.utc.iso8601(3))
  end
end
