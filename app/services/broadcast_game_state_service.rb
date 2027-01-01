# Tells the overlay and the judges' live protocol pages what a saved change of a game's result or hide_roles did: the
# protocol form and the admin both save them without a journal write, and call this with the game they saved. Only a
# difference goes out. A journal write announces its own changes (ProtocolJournalService).
#
# Another request may save the game at the same moment, so neither state comes from the caller's attributes: the old one
# is the row its save replaced, the new one is the row as stored now. The request that made a change always sees it.
class BroadcastGameStateService
  def self.call(game:)
    new(game).call
  end

  def initialize(game)
    @game = game
  end

  def call
    replaced = @game.replaced_state
    return unless replaced

    @game.with_stored_state do |stored|
      broadcast_phase(stored) if stored.in_progress? != replaced.in_progress?
      broadcast_role_visibility(stored) if stored.roles_public? != replaced.roles_public?
    end
  end

  private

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
