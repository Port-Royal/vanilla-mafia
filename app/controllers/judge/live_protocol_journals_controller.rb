# The journal as the live protocol page replays it, with who leads: a page that is not the writer reads it again on
# every change LiveProtocolChannel signals, and after taking the game over.
class Judge::LiveProtocolJournalsController < Judge::LiveProtocolBaseController
  def show
    no_store
    render json: { players: @game.live_protocol_players, events: @game.game_protocol_events.order(:position), writer: judge_writer }
  end
end
