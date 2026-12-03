# Reads the batch of events a live protocol write sends, for both of its clients: the web page and the API. A batch is
# an array of events, or absent for none; anything else raises Invalid, which each client answers in its own format.
module ProtocolJournalBatch
  Invalid = Class.new(StandardError)

  private

  def journal_batch
    raise Invalid, "events must be an array" unless params[:events].nil? || params[:events].is_a?(Array)

    params.permit(events: ProtocolJournalService::EVENT_FIELDS).fetch(:events, [])
  end
end
