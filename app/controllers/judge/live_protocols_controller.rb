class Judge::LiveProtocolsController < Judge::LiveProtocolBaseController
  layout "focus"

  def show
    @players = @game.game_participations.includes(:player).where.not(seat: nil).order(:seat).map do |participation|
      { seat: participation.seat, name: participation.player.name, role_code: participation.role_code, status: participation.status }
    end
    @events = @game.game_protocol_events.order(:position)
    @texts = screen_texts
  end

  private

  # The player summary is for the review after the game, so a game in progress goes without it.
  def screen_texts
    texts = t("live_protocols.screen")
    @game.in_progress? ? texts.except(:summary) : texts
  end
end
