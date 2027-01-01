# Tells the overlay and the judges' live protocol pages what a saved change of a game's result or hide_roles did: the
# protocol form and the admin both save them without a journal write. The caller passes the state from before the save,
# and only a difference goes out. A journal write announces its own changes (ProtocolJournalService).
#
# The new state is the stored one, not the caller's record: another request may have saved the other of the two fields
# since the caller loaded the game.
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
    @game.with_stored_state do |stored|
      broadcast_phase(stored) if stored.in_progress? != @was_in_progress
      broadcast_role_visibility(stored) if stored.roles_public? != @roles_were_public || changed_meanwhile?(stored)
    end
  end

  private

  # The caller's old state is then outdated too, so a change of the visibility may not show as a difference.
  def changed_meanwhile?(stored)
    stored.result != @game.result || stored.hide_roles != @game.hide_roles
  end

  # The overlay switches OBS scenes on the phase. The judges' pages watching the live protocol hear of it too: the
  # journal they read says whether the game is finished.
  def broadcast_phase(stored)
    GameProtocolChannel.broadcast_to(stored, { scope: "phase", phase: stored.overlay_phase })
    LiveProtocolChannel.journal_changed(stored)
  end

  def broadcast_role_visibility(stored)
    if stored.roles_public?
      BroadcastOverlayRolesService.call(game: stored)
    else
      GameProtocolChannel.broadcast_to(stored, { scope: "game", field: "hide_roles", value: "1" })
      GameProtocolChannel.broadcast_to(stored, { scope: "checks", checks: [] })
    end
  end
end
