class GameProtocolChannel < ApplicationCable::Channel
  def subscribed
    game = Game.find_by(id: params[:game_id])

    if game && authorized?(game)
      stream_for game
    else
      # Viewers may not follow a finished game, but a page that still shows it going on needs to know. A deleted game gets
      # no word: its page has nothing to reload to.
      transmit({ scope: "finished" }) if game
      reject
    end
  end

  # An open overlay asks once it is subscribed: a change saved after the page was drawn and before that never reached it.
  # Only what the public page gives away goes out: the version, see GameOverlayState, and the host state.
  def report_version
    state = GameOverlayState.new(Game.find(params[:game_id]))
    transmit({ scope: "version", version: state.version, host_state: state.host_state })
  end

  private

  def authorized?(game)
    return true if game.in_progress?

    current_user && current_user.can_manage_protocols?
  end
end
