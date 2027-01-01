class Judge::LiveProtocolsController < Judge::LiveProtocolBaseController
  layout "focus"

  def show
    @players = @game.live_protocol_players
    @events = @game.game_protocol_events.order(:position)
    @texts = screen_texts
    @writer = judge_writer
    @finished = !@game.in_progress?
  end

  private

  # The player summary is for the review after the game, so a game in progress goes without it.
  def screen_texts
    texts = t("live_protocols.screen")
    @game.in_progress? ? texts.except(:summary) : texts
  end
end
