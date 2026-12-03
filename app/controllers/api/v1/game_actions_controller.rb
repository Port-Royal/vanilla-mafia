# Deleting one judge action (undo, or a delete from the middle) through the code the web live protocol deletes with.
# An action that is already gone answers 204, so a retry after a lost response succeeds.
class Api::V1::GameActionsController < Api::V1::BaseController
  include Api::V1::JournalWrites

  rescue_from(ProtocolJournalService::ActionNotRemovable) do |error|
    render_error(:unprocessable_content, "action_not_removable", error.message, { action_id: params[:action_id], reason: error.reason })
  end

  def destroy
    journal.delete_action(params[:action_id])
    head :no_content
  end
end
