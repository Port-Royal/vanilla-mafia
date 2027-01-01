# Tells the overlay and the judges' live protocol pages what a saved change of a game's result or hide_roles did: the
# protocol form and the admin both save them without a journal write. The caller passes the state from before the save,
# and only a difference goes out. A journal write announces its own changes (ProtocolJournalService).
class BroadcastGameStateService
  def self.call(game:, was_in_progress:, roles_were_public:)
    new(game, was_in_progress, roles_were_public).call
  end

  def initialize(game, was_in_progress, roles_were_public)
    @game = game
    @was_in_progress = was_in_progress
    @roles_were_public = roles_were_public
  end

  def call
    broadcast_phase if @game.in_progress? != @was_in_progress
    broadcast_role_visibility if @game.roles_public? != @roles_were_public
  end

  private

  # The overlay switches OBS scenes on the phase. The judges' pages watching the live protocol hear of it too: the
  # journal they read says whether the game is finished.
  def broadcast_phase
    GameProtocolChannel.broadcast_to(@game, { scope: "phase", phase: @game.overlay_phase })
    LiveProtocolChannel.journal_changed(@game)
  end

  def broadcast_role_visibility
    if @game.roles_public?
      BroadcastOverlayRolesService.call(game: @game)
    else
      GameProtocolChannel.broadcast_to(@game, { scope: "game", field: "hide_roles", value: "1" })
      GameProtocolChannel.broadcast_to(@game, { scope: "checks", checks: [] })
    end
  end
end
