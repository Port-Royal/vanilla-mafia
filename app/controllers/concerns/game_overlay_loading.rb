# What games/overlay.html.erb needs to draw one game, shared by the per-game and the per-table overlay.
module GameOverlayLoading
  extend ActiveSupport::Concern

  private

  def load_game_overlay(game)
    state = GameOverlayState.new(game)
    @game = game
    @participations_by_seat = state.participations_by_seat
    @nominees = state.nominees
    @checks = state.checks
    @shots = state.shots
    @fouls = state.fouls
    @phase = state.phase
    @host_state = state.host_state
    @version = state.version
  end
end
