# The web live protocol claims a game for this browser: before its first write when the game's last writer was another
# one (`take_over: false`, refused while someone leads), and with «Взять ведение» (`take_over: true`).
class Judge::LiveProtocolWritersController < Judge::LiveProtocolBaseController
  before_action :require_writer_id!

  def create
    GameWriterService.new(@game, writer_sender).claim!(take_over: ActiveModel::Type::Boolean.new.cast(params[:take_over]) == true)
    render json: { writer: judge_writer }
  end
end
