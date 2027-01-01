# Writes a game's live protocol journal for every client: the web live protocol page and the API (MafHost). A batch of
# events is saved and a judge action deleted under a lock on the game row, so an overlapping retry sees what the first
# request wrote; every outcome goes through SyncProtocolEventService and the overlay hears of what changed once the
# write commits. A refusal raises one of the errors below, which rolls the whole write back.
#
# A retry after a lost response must succeed, so the game state, the rules version and the writer only matter when the
# request would change something: a batch whose client ids the game already knows, or a delete of an action that is
# gone, succeeds whatever they are. A write that changes something claims the game for its sender or is refused when
# another writer leads (GameWriterService), and tells the judges' pages that the journal changed. The deleted client ids stay known (GameProtocolTombstone), so a late duplicate of the
# request that wrote them cannot write them back.
class ProtocolJournalService
  EVENT_FIELDS = [ :client_id, :action_id, :kind, :phase, :day_number, :actor_seat, :text, { target_seats: [], metadata: {} } ].freeze
  REJECTED = [ ActiveRecord::RecordInvalid, ActiveRecord::RecordNotFound, ActiveRecord::InvalidForeignKey ].freeze

  Refused = Class.new(StandardError)
  GameFinished = Class.new(Refused)
  # The game was finished and its result reset after the judge made the finish: saved now, it would finish the game again.
  # A kind of GameFinished: the web page answers both the same.
  FinishOutdated = Class.new(GameFinished)

  class RulesVersionMismatch < Refused
    attr_reader :client

    def initialize(client)
      @client = client
      super("rules version #{client} is not #{GameProtocolEvent::RULES_VERSION}")
    end
  end

  # The event a write or a revert refused, with the fields and Rails error types; a refusal outside validation is
  # a base "rejected".
  class EventRejected < Refused
    attr_reader :details

    def initialize(error, **details)
      record = error.record if error.is_a?(ActiveRecord::RecordInvalid)
      errors = record.is_a?(GameProtocolEvent) ? record.errors.details.transform_values { |list| list.pluck(:error) } : { base: [ :rejected ] }
      @details = details.merge(errors:)
      super(error.message)
    end
  end

  # `depended_on`: later events depend on the action (GameProtocolEvent.removable_group?).
  class ActionNotRemovable < Refused
    attr_reader :reason

    def initialize(reason, message)
      @reason = reason
      super(message)
    end
  end

  # `sender` is the client writing (GameWriter::Sender). The web page sends no rules version: it is served with the
  # matching rules. `finishes_count` is Game#finishes_count as the client knew it when the judge made the events; an
  # older MafHost sends none, and its finish is then never outdated.
  def initialize(game, sender:, rules_version: GameProtocolEvent::RULES_VERSION, finishes_count: nil)
    @game = game
    @sender = sender
    @rules_version = rules_version
    @finishes_count = finishes_count
  end

  # Saves the events the game does not know yet, in the given order, and returns every distinct client id of the batch.
  # A client id is compared as the text it is stored as, so a number sent for it is known on a retry.
  def write(events)
    @game.with_lock { with_overlay_broadcasts { save_new_events(events) } }
    client_ids(events).uniq
  end

  # Deletes every event of the action, last first, reverting each.
  def delete_action(action_id)
    @game.with_lock { with_overlay_broadcasts { destroy_action(action_id) } }
  end

  private

  def save_new_events(events)
    fresh = new_events(events)
    return if fresh.empty?

    check_writable!
    destroy_old_finish
    fresh.each { |attrs, index| save_event(attrs, index) }
    announce_journal_change
  end

  def new_events(events)
    ids = client_ids(events)
    known = @game.game_protocol_events.where(client_id: ids).pluck(:client_id) + @game.game_protocol_tombstones.where(client_id: ids).pluck(:client_id)
    events.each_with_index.uniq { |attrs, _index| attrs[:client_id].to_s }.reject { |attrs, _index| known.include?(attrs[:client_id].to_s) }
  end

  def client_ids(events)
    events.pluck(:client_id).map(&:to_s)
  end

  def save_event(attrs, index)
    raise FinishOutdated if attrs[:kind] == "game_finished" && finished_since?

    position = @game.game_protocol_events.maximum(:position).to_i + 1
    SyncProtocolEventService.apply(@game.game_protocol_events.create!(attrs.merge(position:)), @overlay)
  rescue *REJECTED => error
    raise EventRejected.new(error, client_id: attrs[:client_id], index:)
  end

  def finished_since?
    @finishes_count && @finishes_count.to_s != @game.finishes_count.to_s
  end

  def destroy_action(action_id)
    action = @game.game_protocol_events.where(action_id:).order(:position)
    return if action.empty?

    check_writable!
    destroy_old_finish
    events = action.to_a
    raise ActionNotRemovable.new("depended_on", "action cannot be deleted") unless events.empty? || GameProtocolEvent.removable_group?(events)

    events.reverse_each { |event| destroy_event(event) }
    announce_journal_change
  end

  # Only a game in progress is written, so a finish in its journal is from before the result was reset. Nobody reads it
  # any more (Game#readable_journal), and events after it would leave it in the middle of the journal.
  def destroy_old_finish
    @game.game_protocol_events.where(kind: "game_finished").find_each { |event| destroy_event(event) }
  end

  def destroy_event(event)
    SyncProtocolEventService.revert(event, @overlay)
    event.destroy!
    @game.game_protocol_tombstones.create!(client_id: event.client_id, action_id: event.action_id, deleted_at: Time.current)
  rescue *REJECTED => error
    raise EventRejected.new(error, client_id: event.client_id)
  end

  def check_writable!
    raise RulesVersionMismatch, @rules_version unless @rules_version == GameProtocolEvent::RULES_VERSION
    raise GameFinished unless @game.in_progress?

    GameWriterService.new(@game, @sender).claim_for_write!
  end

  def announce_journal_change
    ActiveRecord.after_all_transactions_commit { LiveProtocolChannel.journal_changed(@game) }
  end

  # The outcomes note the seats they change; the lists the overlay shows are compared before and after the write.
  def with_overlay_broadcasts
    @overlay = JournalOverlayUpdate.new(@game)
    before = JournalOverlayUpdate.lists(@game)
    yield
    JournalOverlayUpdate.lists(@game).each { |scope, payload| @overlay.list_changed(scope) unless payload == before[scope] }
    @overlay.send_after_commit
  end
end
