# The journal as the live protocol page replays it, with who leads: a page that is not the writer reads it again on
# every change LiveProtocolChannel signals, and after taking the game over; the writer's page reads it to learn that the
# game was finished elsewhere, or that another `writer` took it while the page's channel was down. A finished game names
# no writer, so `finished` tells it from a game nobody leads; `finishes_count` tells of a finish whose result was reset.
class Judge::LiveProtocolJournalsController < Judge::LiveProtocolBaseController
  def show
    no_store
    render json: {
      players: @game.live_protocol_players,
      events: @game.game_protocol_events.order(:position),
      writer: judge_writer,
      finished: !@game.in_progress?,
      finishes_count: @game.finishes_count
    }
  end
end
