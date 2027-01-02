# Shared access control for the live protocol: `User#live_protocol_access?`, the same rule as the API.
class Judge::LiveProtocolBaseController < ApplicationController
  before_action :authenticate_user!
  before_action :require_live_protocol_access!
  before_action :set_game

  # A write or a claim another writer refuses answers who leads, for the page to show it.
  rescue_from(GameWriterService::Conflict) do |error|
    render json: { writer: GameWriterSerializer.new(error.writer).for_judges }, status: :conflict
  end

  # A finished game refuses a write or a claim with the number of its finishes, as read under the lock that decided it: an
  # answer that comes late then does not take a newer unsent finish off the page.
  rescue_from(ProtocolJournalService::GameFinished) { render json: { finishes_count: @game.finishes_count }, status: :conflict }

  private

  def require_live_protocol_access!
    head :not_found unless current_user.live_protocol_access?
  end

  def set_game
    @game = Game.find_by!(slug: params[:id])
  end

  # A web writer is one browser's session of the page: the random id it keeps for this game in localStorage, sent
  # with every write.
  def writer_sender
    GameWriter::Sender.web(current_user, params[:writer_id])
  end

  def require_writer_id!
    head :unprocessable_content unless params[:writer_id].to_s.length.between?(1, GameWriter::WEB_ID_MAX_LENGTH)
  end

  # Who leads, for the page to tell whether it is the writer; a finished game's claim no longer gates anything.
  def judge_writer
    GameWriterSerializer.new(@game.game_writer).for_judges if @game.in_progress?
  end
end
