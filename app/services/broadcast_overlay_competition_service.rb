# Tells the overlays of the competition's games in progress its current name. The overlay does not name the parents.
class BroadcastOverlayCompetitionService
  # The save is committed by then: an error here must not make it look refused, so it is only reported.
  def self.call(competition:)
    competition.games.in_progress.each do |game|
      game.with_stored_state do |stored|
        GameProtocolChannel.broadcast_to(stored, { scope: "game", field: "competition", value: stored.competition.name })
      end
    end
  rescue StandardError => error
    Sentry.capture_exception(error)
  end
end
