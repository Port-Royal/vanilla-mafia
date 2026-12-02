# The journal of a game, ordered by position. The ETag follows only what a client compares journals by: the rules
# version, the result and the client ids in order. An undo followed by a new event keeps the count and the last
# position, so neither may be part of it; events are never edited, so their ids and order are enough. The ids go in as
# JSON: the cache key joins array items with '/', and a client id may hold one.
class Api::V1::GameEventsController < Api::V1::BaseController
  before_action :set_game

  def index
    events = @game.game_protocol_events.order(:position).to_a
    return unless stale?(etag: [ GameProtocolEvent::RULES_VERSION, @game.result, events.map(&:client_id).to_json ])

    render json: { rules_version: GameProtocolEvent::RULES_VERSION, result: @game.result, events: events.map { |event| event_json(event) } }
  end

  private

  def event_json(event)
    event.slice(:position, :client_id, :action_id, :kind, :phase, :day_number, :actor_seat, :target_seats, :text, :metadata)
         .merge(created_at: event.created_at.utc.iso8601(3))
  end
end
