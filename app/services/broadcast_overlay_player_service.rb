# Tells the overlays of the games in progress the current name and photo of a player seated there.
class BroadcastOverlayPlayerService
  def self.call(player:)
    new(player).call
  end

  def initialize(player)
    @player = player
  end

  # The seat and the player are read as stored while no one else can save the game, so a judge who gives the seat to
  # another player does it either before the message, and none goes out, or after it.
  #
  # The save is committed by then: an error here must not make it look refused, so it is only reported.
  def call
    @player.games.in_progress.each do |game|
      game.with_stored_state { |stored| broadcast_seat(stored) }
    end
  rescue StandardError => error
    Sentry.capture_exception(error)
  end

  private

  def broadcast_seat(stored)
    participation = stored.game_participations.where.not(seat: nil).find_by(player_id: @player.id)
    return unless participation

    GameProtocolChannel.broadcast_to(stored, { scope: "participation", seat: participation.seat, **OverlayPlayer.payload(participation.player) })
  end
end
