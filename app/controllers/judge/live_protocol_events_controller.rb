# The web live protocol's send queue. The write logic is ProtocolJournalService, shared with the API; this page keeps
# its own answers: a bare 409 for a finished game, a 409 with the writer when another writer leads, and
# `{errors: [message]}` for a refusal.
class Judge::LiveProtocolEventsController < Judge::LiveProtocolBaseController
  before_action :require_writer_id!

  rescue_from(ProtocolJournalService::GameFinished) { head :conflict }
  rescue_from(ProtocolJournalService::EventRejected, ProtocolJournalService::ActionNotRemovable) do |error|
    render json: { errors: [ error.message ] }, status: :unprocessable_content
  end

  def create
    render json: { saved: journal.write(params.permit(events: ProtocolJournalService::EVENT_FIELDS).fetch(:events, [])) }
  end

  def destroy
    journal.delete_action(params[:action_id])
    head :no_content
  end

  private

  def journal
    ProtocolJournalService.new(@game, sender: writer_sender)
  end
end
