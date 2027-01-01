class GameProtocolChannel < ApplicationCable::Channel
  def subscribed
    game = Game.find_by(id: params[:game_id])

    if game && authorized?(game)
      stream_for game
    else
      reject
    end
  end

  # An open overlay asks once it is subscribed: a change saved after the page was drawn and before that never reached it.
  # Only the version of what the public page shows goes out, see GameOverlayState.
  def report_version
    transmit({ scope: "version", version: GameOverlayState.new(Game.find(params[:game_id])).version })
  end

  private

  def authorized?(game)
    return true if game.in_progress?

    current_user && current_user.can_manage_protocols?
  end
end
