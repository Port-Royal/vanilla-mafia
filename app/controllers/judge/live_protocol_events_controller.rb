# The web live protocol's send queue. The write logic is ProtocolJournalService, shared with the API; this page keeps
# its own answers: a bare 409 for a finished game, or for a finish made before the game was finished and reset, a 409 with
# the writer when another writer leads, and `{errors: [message]}` for a refusal, a malformed or too large batch included.
class Judge::LiveProtocolEventsController < Judge::LiveProtocolBaseController
  include ProtocolJournalBatch

  before_action :require_writer_id!

  rescue_from(ProtocolJournalService::GameFinished) { head :conflict }
  rescue_from(ProtocolJournalService::EventRejected, ProtocolJournalService::ActionNotRemovable,
              ProtocolJournalBatch::Invalid, ProtocolJournalBatch::TooLarge) do |error|
    render json: { errors: [ error.message ] }, status: :unprocessable_content
  end

  def create
    render json: { saved: journal.write(journal_batch) }
  end

  def destroy
    journal.delete_action(params[:action_id])
    head :no_content
  end

  private

  def journal
    ProtocolJournalService.new(@game, sender: writer_sender, finishes_count: params[:finishes_count])
  end
end
