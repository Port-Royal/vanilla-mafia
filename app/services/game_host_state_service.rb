# Keeps the host state a client reports for a game and shows it on the overlay (contract: "Host state" in
# docs/superpowers/specs/2026-12-02-mafhost-api-design.md). It is a write like a journal write: under the game's row
# lock, a state the stored one already covers (same writer, sent no later) changes nothing and is answered as not
# applied, whatever the game, the rules version or the writer are by now; anything else needs the current rules
# version, a game in progress and the writer claim (GameWriterService#claim_for_write!), then valid values. The server
# stamps the receipt time, and the overlay hears of the new state on the public GameProtocolChannel once it commits:
# the phase, the timer and the speaker, which the room sees anyway, and the state's age. Another request may store a
# newer state between the commit and the message, so the message carries the state stored when it goes out: the last one
# is never out of date.
class GameHostStateService
  Result = Data.define(:applied, :host_state)

  # The state failed validation; `errors` holds the Rails error types per field.
  class Invalid < StandardError
    attr_reader :errors

    def initialize(record)
      @errors = record.errors.details.transform_values { |list| list.pluck(:error) }
      super(record.errors.full_messages.to_sentence)
    end
  end

  # `sender` is the client writing (GameWriter::Sender).
  def initialize(game, sender:, rules_version:)
    @game = game
    @sender = sender
    @rules_version = rules_version
  end

  # `attributes`: phase, timer, speaker_seat and sent_at, as the client sent them.
  def report(attributes)
    @game.with_lock { store(attributes) }
  end

  private

  def store(attributes)
    stored = @game.game_host_state
    return Result.new(applied: false, host_state: stored) if stored && stored.repeated_by?(@sender, GameHostState.parse_time(attributes[:sent_at]))

    check_writable!
    state = stored || @game.build_game_host_state
    state.assign_attributes(attributes.except(:sent_at).merge(sent_at_text: attributes[:sent_at], api_token: @sender.api_token, received_at: Time.current))
    raise Invalid, state unless state.save

    ActiveRecord.after_all_transactions_commit { broadcast }
    Result.new(applied: true, host_state: state)
  end

  # A state removed meanwhile, with the token that sent it, sends nothing, as its removal does.
  def broadcast
    @game.with_stored_state do |stored|
      state = stored.game_host_state
      GameProtocolChannel.broadcast_to(stored, { scope: "host_state" }.merge(state.overlay_payload(Time.current))) if state
    end
  end

  def check_writable!
    raise ProtocolJournalService::RulesVersionMismatch, @rules_version unless @rules_version == GameProtocolEvent::RULES_VERSION
    raise ProtocolJournalService::GameFinished unless @game.in_progress?

    GameWriterService.new(@game, @sender).claim_for_write!
  end
end
