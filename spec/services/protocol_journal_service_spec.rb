require "rails_helper"

RSpec.describe ProtocolJournalService do
  let_it_be(:role_don) { create(:role, code: "don") }

  let(:game) { create(:game) }
  let!(:seat_two) { create(:game_participation, game:, seat: 2, role_code: nil) }
  let_it_be(:token) { create(:api_token) }
  let_it_be(:other_token) { create(:api_token) }

  let(:sender) { GameWriter::Sender.api(token) }
  let(:service) { described_class.new(game, sender:) }
  let(:journal) { game.game_protocol_events.order(:position) }
  let(:note) { { client_id: "c1", action_id: "a1", kind: "note", phase: "day", day_number: 1, text: "hello" } }
  let(:left) { note.merge(client_id: "c2", kind: "player_left", target_seats: [ 2 ], metadata: { reason: "voted" }) }
  let(:sent) { [] }
  let(:judges) { [] }
  let(:judge_games) { [] }

  before do
    allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| sent << payload }
    allow(LiveProtocolChannel).to receive(:broadcast_to) do |target, payload|
      judge_games << target
      judges << payload
    end
  end

  describe "#write" do
    context "with new events" do
      let!(:saved) { service.write([ note, left, note.merge(text: "again") ]) }

      it "returns every distinct client id" do
        expect(saved).to eq(%w[c1 c2])
      end

      it "saves them in order at the next positions" do
        expect(journal.map { |event| [ event.client_id, event.position, event.text ] }).to eq([ [ "c1", 1, "hello" ], [ "c2", 2, "hello" ] ])
      end

      it "applies the outcomes" do
        expect(seat_two.reload.status).to eq("voted_out")
      end

      it "broadcasts what changed for the overlay" do
        expect(sent).to include({ scope: "participation", seat: 2, field: "status", value: "voted_out" }, { scope: "phase", phase: "day" })
      end

      it "claims the game for the sender" do
        expect(game.reload.game_writer.api_token).to eq(token)
      end

      it "tells the judges who leads and that the journal changed" do
        expect(judges.map { |payload| payload[:scope] }).to eq(%w[writer journal])
      end

      it "tells the judges of this game" do
        expect(judge_games).to eq([ game, game ])
      end
    end

    context "with the finish from before the result was reset" do
      before do
        create(:game_protocol_event, game:, client_id: "c0", action_id: "a0", position: 1)
        create(:game_protocol_event, game:, client_id: "end", action_id: "a2", position: 2, kind: "game_finished", metadata: { "result" => "draw" })
      end

      it "deletes the old finish before the new events" do
        service.write([ note ])

        expect(journal.pluck(:client_id, :position)).to eq([ [ "c0", 1 ], [ "c1", 2 ] ])
      end

      it "remembers the old finish" do
        service.write([ note ])

        expect(game.game_protocol_tombstones.pluck(:client_id, :action_id)).to eq([ [ "end", "a2" ] ])
      end

      it "keeps one finish when the game is finished again" do
        service.write([ note.merge(kind: "game_finished", metadata: { result: "peace_victory" }) ])

        expect([ journal.pluck(:client_id), game.reload.result ]).to eq([ %w[c0 c1], "peace_victory" ])
      end

      it "keeps it when the new events are refused" do
        capture_error { service.write([ note.merge(kind: "bogus") ]) }

        expect(journal.pluck(:client_id)).to eq(%w[c0 end])
      end

      it "changes nothing for a repeat of the finish alone" do
        service.write([ note.merge(client_id: "end", kind: "game_finished", metadata: { result: "draw" }) ])

        expect([ journal.pluck(:client_id), game.reload.result, judges ]).to eq([ %w[c0 end], "in_progress", [] ])
      end
    end

    context "when an event finishes the game" do
      it "tells the judges that the journal changed and the game is finished" do
        service.write([ note, note.merge(client_id: "c2", kind: "game_finished", metadata: { result: "draw" }) ])

        expect(judges.last).to eq({ scope: "journal", finished: true, finishes_count: 1 })
      end
    end

    context "with an event of no kind" do
      it "rejects it" do
        expect { service.write([ note.except(:kind) ]) }.to raise_error(described_class::EventRejected)
      end
    end

    context "when the game was finished and its result reset" do
      let(:finish) { note.merge(client_id: "end", kind: "game_finished", metadata: { result: "draw" }) }
      let(:service) { described_class.new(game, sender:, finishes_count:) }
      let(:outcome) { -> { [ journal.pluck(:client_id), game.reload.result ] } }

      before { %w[peace_victory in_progress].each { |result| game.update!(result:) } }

      context "with a finish made before that" do
        let(:finishes_count) { 0 }

        it "refuses the finish as outdated, a kind of finished game" do
          expect { service.write([ finish ]) }.to raise_error(described_class::FinishOutdated) { |error| expect(error).to be_a(described_class::GameFinished) }
        end

        it "saves nothing of its batch and tells nobody" do
          capture_error { service.write([ note, finish ]) }

          expect([ outcome.call, GameWriter.exists?(game:), sent, judges ]).to eq([ [ [], "in_progress" ], false, [], [] ])
        end

        it "writes the other events" do
          service.write([ note ])

          expect(outcome.call).to eq([ [ "c1" ], "in_progress" ])
        end

        it "accepts a retry of a finish that was saved" do
          create(:game_protocol_event, game:, client_id: "end", kind: "game_finished", metadata: { "result" => "draw" })

          expect([ service.write([ finish ]), game.reload.result ]).to eq([ [ "end" ], "in_progress" ])
        end

        it "names another writer first" do
          create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)

          expect { service.write([ finish ]) }.to raise_error(GameWriterService::Conflict)
        end
      end

      context "with a finish made since" do
        let(:finishes_count) { 1 }

        it "finishes the game" do
          service.write([ finish ])

          expect(outcome.call).to eq([ [ "end" ], "draw" ])
        end
      end

      context "with a finish that does not say when it was made" do
        let(:service) { described_class.new(game, sender:) }

        it "finishes the game" do
          service.write([ finish ])

          expect(outcome.call).to eq([ [ "end" ], "draw" ])
        end
      end
    end

    context "when another writer leads" do
      before { create(:game_writer, :api, game:, user: other_token.user, api_token: other_token) }

      it "refuses something new with the writer" do
        expect { service.write([ note ]) }.to raise_error(GameWriterService::Conflict) { |error| expect(error.writer).to eq(game.game_writer) }
      end

      it "saves nothing and tells nobody" do
        capture_conflict { service.write([ note ]) }

        expect([ journal.count, sent, judges ]).to eq([ 0, [], [] ])
      end

      it "accepts a retry that adds nothing" do
        create(:game_protocol_event, game:, client_id: "c1")

        expect(service.write([ note ])).to eq([ "c1" ])
      end

      it "tells the judges nothing for a retry that adds nothing" do
        create(:game_protocol_event, game:, client_id: "c1")
        service.write([ note ])

        expect(judges).to be_empty
      end
    end

    context "when the game is finished and another writer leads" do
      let(:game) { create(:game, result: "draw") }

      before { create(:game_writer, :api, game:, user: other_token.user, api_token: other_token) }

      it "names the finished game first" do
        expect { service.write([ note ]) }.to raise_error(described_class::GameFinished)
      end
    end

    context "when another writer leads and an event is invalid" do
      before { create(:game_writer, :api, game:, user: other_token.user, api_token: other_token) }

      it "names the writer before the validation" do
        expect { service.write([ note.merge(kind: "bogus") ]) }.to raise_error(GameWriterService::Conflict)
      end
    end

    context "when the game knows some of the client ids" do
      before do
        create(:game_protocol_event, game:, client_id: "c1", position: 4)
        create(:game_protocol_tombstone, game:, client_id: "c2")
        create(:game_protocol_tombstone, client_id: "c3")
      end

      it "saves only the unknown ones and lists all" do
        expect([ service.write([ note, left, note.merge(client_id: "c3") ]), journal.pluck(:client_id, :position) ])
          .to eq([ %w[c1 c2 c3], [ [ "c1", 4 ], [ "c3", 5 ] ] ])
      end
    end

    context "when the game knows a client id that is sent as a number" do
      before { create(:game_protocol_event, game:, client_id: "5", position: 1) }

      it "counts it as known and lists it as stored" do
        expect([ service.write([ note.merge(client_id: 5) ]), journal.pluck(:client_id) ]).to eq([ [ "5" ], [ "5" ] ])
      end
    end

    context "with a client id sent both as a number and as text" do
      it "saves the first and lists it once" do
        expect([ service.write([ note.merge(client_id: 5), note.merge(client_id: "5", text: "again") ]), journal.pluck(:text) ])
          .to eq([ [ "5" ], [ "hello" ] ])
      end
    end

    context "when the write is rolled back by an outer transaction" do
      before do
        ActiveRecord::Base.transaction do
          service.write([ left ])
          raise ActiveRecord::Rollback
        end
      end

      it "broadcasts nothing" do
        expect([ sent, judges ]).to eq([ [], [] ])
      end
    end

    context "when an outcome fails another record's validation" do
      let(:best_move) { note.merge(kind: "best_move", actor_seat: 2, target_seats: [ 2, 3, 4 ]) }

      it "names the event with a base refusal" do
        expect(capture_error { service.write([ best_move ]) }.details).to eq(client_id: "c1", index: 0, errors: { base: [ :rejected ] })
      end
    end

    context "when the write fails for another reason" do
      before { allow(SyncProtocolEventService).to receive(:apply).and_raise(ArgumentError, "bug") }

      it "lets the error through" do
        expect { service.write([ note ]) }.to raise_error(ArgumentError, "bug")
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      it "refuses something new" do
        expect { service.write([ note ]) }.to raise_error(described_class::GameFinished)
      end

      it "accepts a retry that adds nothing" do
        create(:game_protocol_event, game:, client_id: "c1")

        expect(service.write([ note ])).to eq([ "c1" ])
      end
    end

    context "with another rules version" do
      let(:service) { described_class.new(game, sender:, rules_version: GameProtocolEvent::RULES_VERSION + 1) }

      it "refuses something new and tells the client's version" do
        expect { service.write([ note ]) }
          .to raise_error(an_instance_of(described_class::RulesVersionMismatch).and(having_attributes(client: GameProtocolEvent::RULES_VERSION + 1)))
      end

      it "says both versions in the message" do
        expect { service.write([ note ]) }
          .to raise_error("rules version #{GameProtocolEvent::RULES_VERSION + 1} is not #{GameProtocolEvent::RULES_VERSION}")
      end

      it "accepts a retry that adds nothing" do
        create(:game_protocol_tombstone, game:, client_id: "c1")

        expect(service.write([ note ])).to eq([ "c1" ])
      end
    end

    context "when the game is finished and the rules version differs" do
      let(:game) { create(:game, result: "draw") }
      let(:service) { described_class.new(game, sender:, rules_version: 1) }

      it "names the rules version first" do
        expect { service.write([ note ]) }.to raise_error(described_class::RulesVersionMismatch)
      end
    end

    context "when an event is invalid" do
      let(:bad) { note.merge(client_id: "c3", kind: "bogus", metadata: "text") }
      let(:error) { capture_error { service.write([ note, note, bad ]) } }

      it "names the event, its index in the batch and the errors" do
        expect(error.details).to eq(client_id: "c3", index: 2, errors: { kind: [ :inclusion ], metadata: [ :invalid ] })
      end

      it "keeps the validation message" do
        expect(I18n.with_locale(:en) { error.message }).to eq("Validation failed: Kind is not included in the list, Metadata is invalid")
      end

      it "saves nothing of the batch" do
        error

        expect(journal.count).to eq(0)
      end

      it "broadcasts nothing" do
        error

        expect(sent).to be_empty
      end
    end

    context "when an event is refused outside validation" do
      let(:error) { capture_error { service.write([ note, left ]) } }

      before do
        allow(SyncProtocolEventService).to receive(:apply).and_call_original
        allow(SyncProtocolEventService).to receive(:apply).with(having_attributes(kind: "player_left"), anything).and_raise(ActiveRecord::RecordNotFound, "gone")
      end

      it "names the event with a base refusal" do
        expect([ error.details, error.message ]).to eq([ { client_id: "c2", index: 1, errors: { base: [ :rejected ] } }, "gone" ])
      end

      it "saves nothing of the batch" do
        error

        expect(journal.count).to eq(0)
      end
    end

    # The event checks its role codes when it is saved; an admin may remove the role before the seats are written.
    context "when a dealt role is removed before the seats are written" do
      let(:deal) { note.merge(kind: "roles", phase: "deal", day_number: 0, metadata: { roles: { "2" => "dropped" } }) }
      let(:error) { capture_error { service.write([ deal ]) } }

      before do
        create(:role, code: "dropped")
        allow(SyncProtocolEventService).to receive(:apply).and_wrap_original do |apply, *args|
          Role.where(code: "dropped").delete_all
          apply.call(*args)
        end
      end

      it "names the event with a base refusal" do
        expect([ error.details, error.message ]).to eq([ { client_id: "c1", index: 0, errors: { base: [ :rejected ] } }, "Возникли ошибки: Роль «dropped» не найдена" ])
      end

      it "leaves the seat without the role" do
        error

        expect(seat_two.reload.role_code).to be_nil
      end
    end

    context "when an outcome fails on a foreign key" do
      let(:error) { capture_error { service.write([ note ]) } }

      before { allow(SyncProtocolEventService).to receive(:apply).and_raise(ActiveRecord::InvalidForeignKey, "fk") }

      it "names the event with a base refusal" do
        expect(error.details).to eq(client_id: "c1", index: 0, errors: { base: [ :rejected ] })
      end
    end
  end

  # The messages go out under the lock taken after the commit, so what happens just before it falls between the two.
  describe "a change another request makes between the commit and the messages" do
    let_it_be(:role_sheriff) { create(:role, code: "sheriff") }

    let(:hide_roles) { false }
    let(:game) { create(:game, hide_roles:) }
    let!(:seat_three) { create(:game_participation, game:, seat: 3, role_code: "don") }
    let(:deal) { note.merge(kind: "roles", phase: "deal", day_number: 0, metadata: { roles: { "2" => "sheriff" } }) }
    let(:shot) { note.merge(client_id: "c3", kind: "shot", phase: "night", target_seats: [ 3 ]) }
    let(:check) { note.merge(client_id: "c4", kind: "sheriff_check", phase: "night", actor_seat: 2, target_seats: [ 3 ], metadata: { result: "black" }) }
    let(:finish) { note.merge(client_id: "c5", kind: "game_finished", metadata: { result: "draw" }) }
    let(:change_game) { ->(changes) { Game.where(id: game.id).update_all(changes) } }
    let(:change_seat) { ->(changes) { GameParticipation.where(id: seat_two.id).update_all(changes) } }
    let(:role_message) { ->(seat, value) { { scope: "participation", seat:, field: "role_code", value: } } }
    let(:shots_message) { { scope: "shots", shots: [ { night: 2, target_seat: 3 } ] } }
    let(:role_fields) { sent.pluck(:field) & %w[role_code hide_roles] }
    let(:finished_signals) { judges.select { |payload| payload[:scope] == "journal" }.pluck(:finished) }

    before do
      allow(game).to receive(:with_stored_state).and_wrap_original do |original, &block|
        meanwhile.call
        original.call(&block)
      end
      service.write(events)
    end

    context "when it hides the roles" do
      let(:meanwhile) { -> { change_game.call(hide_roles: true) } }
      let(:events) { [ deal, shot, check ] }

      it "sends no role" do
        expect(role_fields).to be_empty
      end

      it "still sends the shots" do
        expect(sent).to include(shots_message)
      end

      it "sends no check" do
        expect(sent.pluck(:checks).compact).to all(be_empty)
      end
    end

    context "when it sets the game the write finished back in progress with hidden roles" do
      let(:hide_roles) { true }
      let(:meanwhile) { -> { change_game.call(result: "in_progress") } }
      let(:events) { [ check, finish ] }

      it "reveals no role" do
        expect(role_fields).to be_empty
      end

      it "sends no check" do
        expect(sent.pluck(:checks).compact).to all(be_empty)
      end
    end

    context "when it sets the game the write finished back in progress and tells the judges" do
      let(:other_game) { Game.find(game.id) }
      let(:meanwhile) do
        lambda do
          other_game.update!(result: "in_progress")
          BroadcastGameStateService.call(game: other_game)
        end
      end
      let(:events) { [ finish ] }

      it "does not tell the judges after it that the game is finished" do
        expect(finished_signals).to eq([ false, false ])
      end
    end

    context "when it finishes the game the write left in progress" do
      let(:meanwhile) { -> { change_game.call(result: "draw") } }
      let(:events) { [ note ] }

      it "tells the judges that the game is finished" do
        expect(finished_signals).to eq([ true ])
      end
    end

    context "when it takes the game over" do
      let(:meanwhile) { -> { GameWriterService.new(Game.find(game.id), GameWriter::Sender.api(other_token)).claim!(take_over: true) } }
      let(:events) { [ note ] }

      it "names the new writer in the last message about the writer" do
        expect(judges.pluck(:writer).compact.last).to include(device: other_token.name)
      end
    end

    context "when it reveals the roles" do
      let(:hide_roles) { true }
      let(:meanwhile) { -> { change_game.call(hide_roles: false) } }
      let(:events) { [ deal, shot ] }

      it "sends the written role and the shot" do
        expect(sent).to include(role_message.call(2, "sheriff"), shots_message)
      end
    end

    context "when it changes the same seat" do
      let(:meanwhile) { -> { change_seat.call(role_code: "don", status: "banned") } }
      let(:events) { [ deal, left ] }

      it "sends the newer values" do
        expect(sent).to include(role_message.call(2, "don"), { scope: "participation", seat: 2, field: "status", value: "banned" })
      end
    end

    context "when it empties the seat" do
      let(:meanwhile) { -> { seat_two.destroy! } }
      let(:events) { [ deal, left, shot ] }

      it "sends nothing for the seat, and the rest" do
        expect([ sent.pluck(:scope), sent ]).to match([ %w[shots phase], include(shots_message) ])
      end
    end
  end

  describe "the lock the messages are sent under" do
    let(:seen) { [] }
    let(:events) { [ left, note.merge(client_id: "c3", kind: "foul", target_seats: [ 2 ]) ] }
    let!(:depth) { Game.connection.open_transactions }

    before do
      allow(game).to receive(:with_stored_state).and_call_original
      allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| seen << [ payload[:scope], Game.connection.open_transactions ] }
      allow(LiveProtocolChannel).to receive(:broadcast_to) { |_target, payload| seen << [ payload[:scope], Game.connection.open_transactions ] }
    end

    it "is taken once for the whole write" do
      service.write(events)

      expect(game).to have_received(:with_stored_state).once
    end

    it "is held for the judges' writer and journal messages, then every message of the overlay" do
      service.write(events)

      expect(seen).to eq(%w[writer journal participation fouls phase].map { |scope| [ scope, depth + 1 ] })
    end

    it "is held for the journal signal when the overlay shows nothing new" do
      service.write([ note ])
      seen.clear
      service.write([ note.merge(client_id: "c9") ])

      expect(seen).to eq([ [ "journal", depth + 1 ] ])
    end

    it "is not taken by a retry, which changes nothing" do
      service.write([ note ])
      service.write([ note ])

      expect(game).to have_received(:with_stored_state).once
    end
  end

  describe "#delete_action" do
    context "with the last action" do
      before do
        service.write([ note, left ])
        sent.clear
      end

      it "deletes its events" do
        service.delete_action("a1")

        expect(journal.count).to eq(0)
      end

      it "reverts the outcomes" do
        service.delete_action("a1")

        expect(seat_two.reload.status).to eq("alive")
      end

      it "keeps the deleted client ids with their action" do
        freeze_time do
          service.delete_action("a1")

          expect(game.game_protocol_tombstones.order(:client_id).map { |row| row.slice(:client_id, :action_id, :deleted_at).symbolize_keys })
            .to eq([ { client_id: "c1", action_id: "a1", deleted_at: Time.current }, { client_id: "c2", action_id: "a1", deleted_at: Time.current } ])
        end
      end

      it "broadcasts the reverted outcome" do
        service.delete_action("a1")

        expect(sent).to include({ scope: "participation", seat: 2, field: "status", value: "alive" })
      end

      it "tells the judges the journal changed" do
        judges.clear
        service.delete_action("a1")

        expect(judges).to eq([ { scope: "journal", finished: false, finishes_count: 0 } ])
      end

      it "does not write the deleted events back on a late duplicate" do
        service.delete_action("a1")

        expect([ service.write([ note, left ]), journal.count ]).to eq([ %w[c1 c2], 0 ])
      end
    end

    context "when no event has the action" do
      it "changes nothing, even with another rules version on a finished game" do
        game.update!(result: "draw")

        expect { described_class.new(game, sender:, rules_version: 1).delete_action("missing") }.not_to raise_error
      end

      it "changes nothing while another writer leads" do
        create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)

        expect { service.delete_action("missing") }.not_to raise_error
      end

      it "tells the judges nothing" do
        service.delete_action("missing")

        expect(judges).to be_empty
      end
    end

    context "when another writer leads" do
      before do
        create(:game_protocol_event, game:, action_id: "a1")
        create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)
      end

      it "refuses" do
        expect { service.delete_action("a1") }.to raise_error(GameWriterService::Conflict)
      end

      it "keeps the action" do
        capture_conflict { service.delete_action("a1") }

        expect(journal.count).to eq(1)
      end
    end

    context "when the game is finished and another writer leads" do
      before do
        create(:game_protocol_event, game:, action_id: "a1")
        create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)
        game.update!(result: "draw")
      end

      it "names the finished game first" do
        expect { service.delete_action("a1") }.to raise_error(described_class::GameFinished)
      end
    end

    context "when the game is finished" do
      before do
        create(:game_protocol_event, game:, action_id: "a1")
        game.update!(result: "draw")
      end

      it "refuses" do
        expect { service.delete_action("a1") }.to raise_error(described_class::GameFinished)
      end

      it "names the rules version first" do
        expect { described_class.new(game, sender:, rules_version: 1).delete_action("a1") }.to raise_error(described_class::RulesVersionMismatch)
      end
    end

    context "with a middle action later events depend on" do
      before do
        create(:game_protocol_event, game:, action_id: "mid", position: 1, kind: "foul")
        create(:game_protocol_event, game:, action_id: "end", position: 2)
      end

      it "refuses because it is depended on" do
        expect { service.delete_action("mid") }
          .to raise_error(an_instance_of(described_class::ActionNotRemovable).and(having_attributes(reason: "depended_on", message: "action cannot be deleted")))
      end
    end

    context "with the finish of a game whose result was reset" do
      let(:late_finish) { note.merge(client_id: "end", action_id: "a2", kind: "game_finished", metadata: { result: "draw" }) }

      before do
        create(:game_protocol_event, game:, client_id: "c1", action_id: "a1", position: 1, kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => "voted" })
        create(:game_protocol_event, game:, client_id: "end", action_id: "a2", position: 2, kind: "game_finished", metadata: { "result" => "draw" })
        seat_two.update!(status: "voted_out")
      end

      it "deletes the finish alone" do
        service.delete_action("a2")

        expect([ journal.pluck(:client_id), seat_two.reload.status, game.reload.result ]).to eq([ [ "c1" ], "voted_out", "in_progress" ])
      end

      it "tells the judges" do
        service.delete_action("a2")

        expect(judges).to include({ scope: "journal", finished: false, finishes_count: 0 })
      end

      it "broadcasts nothing to the overlay" do
        service.delete_action("a2")

        expect(sent).to be_empty
      end

      it "does not finish the game again when the finish arrives late" do
        service.delete_action("a2")
        service.write([ late_finish ])

        expect([ journal.pluck(:client_id), game.reload.result ]).to eq([ [ "c1" ], "in_progress" ])
      end

      it "undoes the action before the finish as the last one" do
        service.delete_action("a1")

        expect([ journal.count, seat_two.reload.status ]).to eq([ 0, "alive" ])
      end

      it "keeps the finish while the game is finished" do
        game.update!(result: "draw")

        expect { service.delete_action("a2") }.to raise_error(described_class::GameFinished)
      end

      context "when it is in the action of other events" do
        before { game.game_protocol_events.find_by!(client_id: "end").update!(action_id: "a1") }

        it "undoes them all" do
          service.delete_action("a1")

          expect([ journal.count, seat_two.reload.status ]).to eq([ 0, "alive" ])
        end
      end

      context "when the delete is refused" do
        before { create(:game_protocol_event, game:, client_id: "c3", action_id: "a3", position: 3) }

        it "keeps the whole journal" do
          capture_error { service.delete_action("a1") }

          expect(journal.pluck(:client_id)).to eq(%w[c1 end c3])
        end
      end
    end

    context "when a revert fails for another reason" do
      before do
        create(:game_protocol_event, game:, action_id: "a1")
        allow(SyncProtocolEventService).to receive(:revert).and_raise(ArgumentError, "bug")
      end

      it "lets the error through" do
        expect { service.delete_action("a1") }.to raise_error(ArgumentError, "bug")
      end
    end

    context "when a revert is refused outside validation" do
      before do
        create(:game_protocol_event, game:, client_id: "c9", action_id: "a1", kind: "player_restored", target_seats: [ 2 ])
        allow(SyncProtocolEventService).to receive(:revert).and_raise(ActiveRecord::RecordNotFound, "gone")
      end

      it "names the event with a base refusal" do
        expect(capture_error { service.delete_action("a1") }.details).to eq(client_id: "c9", errors: { base: [ :rejected ] })
      end
    end
  end

  def capture_error
    yield
    nil
  rescue described_class::Refused => error
    error
  end

  def capture_conflict
    yield
  rescue GameWriterService::Conflict
    nil
  end
end
