# The web live protocol claims a game for this browser: before its first write when the game's last writer was another
# one (`take_over: false`, refused while someone leads or when the game was claimed since `last_claimed_at`, the last claim
# the page knows of), and with «Забрать игру» (`take_over: true`). A finished game answers a bare 409, as a write does.
class Judge::LiveProtocolWritersController < Judge::LiveProtocolBaseController
  before_action :require_writer_id!

  rescue_from(ProtocolJournalService::GameFinished) { head :conflict }

  def create
    GameWriterService.new(@game, writer_sender).claim!(take_over: ActiveModel::Type::Boolean.new.cast(params[:take_over]) == true, last_claimed_at: params[:last_claimed_at])
    render json: { writer: judge_writer }
  end
end
