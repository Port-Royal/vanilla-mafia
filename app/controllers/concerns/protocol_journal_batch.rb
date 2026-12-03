# Reads the batch of events a live protocol write sends, for both of its clients: the web page and the API. A batch is
# an array of at most MAX_SIZE event objects, or absent for none. A batch of another shape raises Invalid, a longer one
# TooLarge; each client answers them in its own format.
module ProtocolJournalBatch
  MAX_SIZE = 500

  Invalid = Class.new(StandardError)
  TooLarge = Class.new(StandardError)

  private

  def journal_batch
    events = params[:events]
    return [] if events.nil?
    raise Invalid, "events must be an array" unless events.is_a?(Array)
    raise TooLarge, "A batch holds at most #{MAX_SIZE} events" if events.size > MAX_SIZE
    raise Invalid, "events must be an array of objects" unless events.all?(ActionController::Parameters)

    params.permit(events: ProtocolJournalService::EVENT_FIELDS).fetch(:events)
  end
end
