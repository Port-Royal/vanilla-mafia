# Claiming a game, taking it over and releasing it (contract: "One writer per game"). A claim of a free game or of the
# sender's own succeeds; a game another writer leads needs `take_over: true`; a finished game is `game_finished`, unless
# the sender already leads it. A release by anyone but the writer changes nothing and still answers 204.
class Api::V1::GameWritersController < Api::V1::BaseController
  before_action :set_game

  rescue_from(ProtocolJournalService::GameFinished) do
    render_error(:conflict, "game_finished", "The game is finished", { result: @game.result })
  end

  def create
    writer = GameWriterService.new(@game, writer_sender).claim!(take_over: ActiveModel::Type::Boolean.new.cast(params[:take_over]) == true)
    render json: { writer: GameWriterSerializer.new(writer).for_api(writer_sender) }
  end

  def destroy
    GameWriterService.new(@game, writer_sender).release!
    head :no_content
  end
end
