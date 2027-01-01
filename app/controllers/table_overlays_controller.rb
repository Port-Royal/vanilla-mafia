# One static OBS URL per table: the page shows whatever game is current at the table and reloads
# onto the next one when TableOverlayChannel announces it.
class TableOverlaysController < ApplicationController
  include GameOverlayLoading

  layout "overlay"

  def show
    @table = params.fetch(:number, Game::DEFAULT_TABLE).to_i
    game = Game.current_at_table(@table)
    load_game_overlay(game) if game
  end

  private

  # The table's current game is the one of the site's day, as TableOverlayChannel announces it, whoever opens the page.
  def resolve_time_zone
    SetPreferences::DEFAULT_TIME_ZONE
  end
end
