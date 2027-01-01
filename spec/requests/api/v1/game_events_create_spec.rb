require "rails_helper"

RSpec.describe "API v1: writing game events" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }
  let_it_be(:role_don) { create(:role, code: "don") }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let!(:seat_two) { create(:game_participation, game:, seat: 2, role_code: nil) }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }
  let(:slug) { game.slug }
  let(:version) { GameProtocolEvent::RULES_VERSION }
  let(:note) { { client_id: "c1", action_id: "a1", kind: "note", phase: "day", day_number: 1, actor_seat: nil, target_seats: [], text: "hello", metadata: {} } }
  let(:left) { note.merge(client_id: "c2", kind: "player_left", text: nil, target_seats: [ 2 ], metadata: { reason: "voted" }) }
  let(:finish) { note.merge(client_id: "c9", action_id: "a9", kind: "game_finished", text: nil, metadata: { result: "mafia_victory" }) }
  let(:body) { { rules_version: version, events: [ note, left ] } }
  let(:journal) { game.game_protocol_events.order(:position) }

  def request!(request_headers)
    post events_api_v1_game_path(slug), params: body, headers: request_headers, as: :json
  end

  def post_events(*events, rules_version: version)
    post events_api_v1_game_path(slug), params: { rules_version:, events: }, headers:, as: :json
  end

  def error_body(code, message, details = {})
    { "error" => { "code" => code, "message" => message, "details" => details } }
  end

  it_behaves_like "an API v1 endpoint behind a token"

  context "without access" do
    before { request!("Authorization" => "Bearer #{create(:api_token).value}") }

    it "saves nothing" do
      expect(journal.count).to eq(0)
    end
  end

  context "with new events" do
    before { request!(headers) }

    it "answers 200 with every saved client id" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => %w[c1 c2] } ])
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end

    it "saves them in the order sent, at the next positions" do
      expect(journal.pluck(:client_id, :position)).to eq([ [ "c1", 1 ], [ "c2", 2 ] ])
    end

    it "stores every field" do
      expect(journal.last).to have_attributes(action_id: "a1", kind: "player_left", phase: "day", day_number: 1, actor_seat: nil,
                                              target_seats: [ 2 ], text: nil, metadata: { "reason" => "voted" })
    end

    it "applies the outcome through the shared write" do
      expect(seat_two.reload.status).to eq("voted_out")
    end
  end

  context "with a batch that repeats a client id" do
    let(:body) { { rules_version: version, events: [ note, note.merge(text: "again"), left ] } }

    before { request!(headers) }

    it "saves it once and lists it once" do
      expect([ json, journal.pluck(:text) ]).to eq([ { "saved" => %w[c1 c2] }, [ "hello", nil ] ])
    end
  end

  context "when the response was lost and the batch is retried" do
    before do
      2.times { request!(headers) }
    end

    it "answers 200 with the same client ids" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => %w[c1 c2] } ])
    end

    it "saves nothing twice" do
      expect(journal.count).to eq(2)
    end
  end

  context "when a retry adds nothing after the game was finished" do
    before do
      post_events(note, finish)
      post_events(note, finish)
    end

    it "answers 200 with the client ids" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => %w[c1 c9] } ])
    end
  end

  context "when a retry adds nothing after a rules version bump" do
    before do
      request!(headers)
      stub_const("GameProtocolEvent::RULES_VERSION", version + 1)
      request!(headers)
    end

    it "answers 200 with the client ids" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => %w[c1 c2] } ])
    end
  end

  context "when an action was written, deleted and its request replayed" do
    before do
      request!(headers)
      delete(action_api_v1_game_path(slug, "a1"), params: { rules_version: version }, headers:)
      request!(headers)
    end

    it "answers 200 with the deleted client ids" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => %w[c1 c2] } ])
    end

    it "writes nothing back" do
      expect([ journal.count, seat_two.reload.status ]).to eq([ 0, "alive" ])
    end
  end

  context "when the batch finishes the game" do
    before { post_events(note, finish) }

    it "saves the finish" do
      expect(journal.last.kind).to eq("game_finished")
    end

    it "writes the result" do
      expect(game.reload.result).to eq("mafia_victory")
    end
  end

  context "when the game is finished" do
    let(:game) { create(:game, result: "draw") }

    before { request!(headers) }

    it "answers 409 game_finished with the result" do
      expect([ response.status, json ]).to eq([ 409, error_body("game_finished", "The game is finished", { "result" => "draw" }) ])
    end

    it "saves nothing" do
      expect(journal.count).to eq(0)
    end
  end

  context "when the game is finished and part of the batch is known" do
    let(:game) { create(:game, result: "draw") }

    before do
      create(:game_protocol_event, game:, client_id: "c1")
      request!(headers)
    end

    it "answers 409 game_finished" do
      expect(json.dig("error", "code")).to eq("game_finished")
    end
  end

  context "when the game was finished elsewhere and its result reset" do
    let(:body) { { rules_version: version, finishes_count:, events: [ note, finish ] } }
    let(:outcome) { -> { [ journal.pluck(:client_id), game.reload.result ] } }

    before do
      %w[peace_victory in_progress].each { |result| game.update!(result:) }
      request!(headers)
    end

    context "with a finish made before that" do
      let(:finishes_count) { 0 }

      it "answers 409 finish_outdated" do
        expect([ response.status, json ])
          .to eq([ 409, error_body("finish_outdated", "The game was finished and its result reset after this finish was made") ])
      end

      it "saves nothing of the batch and claims nothing" do
        expect([ outcome.call, GameWriter.exists?(game:) ]).to eq([ [ [], "in_progress" ], false ])
      end
    end

    context "with other events only, made before that" do
      let(:finishes_count) { 0 }
      let(:body) { { rules_version: version, finishes_count:, events: [ note ] } }

      it "saves them" do
        expect([ response.status, outcome.call ]).to eq([ 200, [ [ "c1" ], "in_progress" ] ])
      end
    end

    { "the current number" => 1, "the current number as text" => "1", "a leading zero" => "01", "null for the number" => nil }.each do |name, given|
      context "with #{name}" do
        let(:finishes_count) { given }

        it "finishes the game" do
          expect([ response.status, outcome.call ]).to eq([ 200, [ %w[c1 c9], "mafia_victory" ] ])
        end
      end
    end

    context "without the number, as MafHost versions before it send" do
      let(:body) { { rules_version: version, events: [ note, finish ] } }

      it "finishes the game" do
        expect([ response.status, outcome.call ]).to eq([ 200, [ %w[c1 c9], "mafia_victory" ] ])
      end
    end
  end

  context "when a finish was saved, the result reset and the finish retried" do
    let(:body) { { rules_version: version, finishes_count: 0, events: [ finish ] } }

    before do
      request!(headers)
      game.reload.update!(result: "in_progress")
      request!(headers)
    end

    it "answers 200 and does not finish the game again" do
      expect([ response.status, json, game.reload.result ]).to eq([ 200, { "saved" => [ "c9" ] }, "in_progress" ])
    end
  end

  context "with an outdated finish while the game is finished" do
    let(:game) { create(:game, result: "draw") }
    let(:body) { { rules_version: version, finishes_count: 5, events: [ finish ] } }

    before { request!(headers) }

    it "names the finished game first" do
      expect(json.dig("error", "code")).to eq("game_finished")
    end
  end

  [ -1, 1.0, "", "one", "1x", "1\n", true, false, [ 1 ], { value: 1 } ].each do |given|
    context "with #{given.inspect} as the number of finishes" do
      let(:body) { { rules_version: version, finishes_count: given, events: [ note ] } }

      before { request!(headers) }

      it "answers 422 invalid_parameter and saves nothing" do
        expect([ response.status, json, journal.count ])
          .to eq([ 422, error_body("invalid_parameter", "Invalid finishes_count", { "parameter" => "finishes_count" }), 0 ])
      end
    end
  end

  context "with a number of finishes that reads as decimal only" do
    let(:body) { { rules_version: version, finishes_count: "09", events: [ note ] } }

    before { request!(headers) }

    it "accepts it" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => [ "c1" ] } ])
    end
  end

  context "with a malformed number of finishes and no rules version" do
    let(:body) { { finishes_count: "one", events: "c1" } }

    before { request!(headers) }

    it "names the missing rules version first" do
      expect(json.dig("error", "code")).to eq("rules_version_required")
    end
  end

  context "with a malformed number of finishes and malformed events" do
    let(:body) { { rules_version: version, finishes_count: "one", events: "c1" } }

    before { request!(headers) }

    it "names the number first" do
      expect(json.dig("error", "code")).to eq("invalid_parameter")
    end
  end

  context "with another rules version" do
    let(:body) { { rules_version: version - 1, events: [ note ] } }

    before { request!(headers) }

    it "answers 409 rules_version_mismatch with both versions" do
      expect([ response.status, json ])
        .to eq([ 409, error_body("rules_version_mismatch", "The rules version of the client does not match the server", { "server" => version, "client" => version - 1 }) ])
    end

    it "saves nothing" do
      expect(journal.count).to eq(0)
    end
  end

  context "with another rules version on a finished game" do
    let(:game) { create(:game, result: "draw") }
    let(:body) { { rules_version: version + 1, events: [ note ] } }

    before { request!(headers) }

    it "names the rules version first" do
      expect(json.dig("error", "code")).to eq("rules_version_mismatch")
    end
  end

  context "with a rules version sent as text" do
    let(:body) { { rules_version: version.to_s, events: [ note ] } }

    before { request!(headers) }

    it "accepts it" do
      expect(json).to eq("saved" => [ "c1" ])
    end
  end

  {
    "a decimal number" => [ GameProtocolEvent::RULES_VERSION.to_f, GameProtocolEvent::RULES_VERSION.to_f.to_s ],
    "a hexadecimal text" => [ "0x#{GameProtocolEvent::RULES_VERSION}", "0x#{GameProtocolEvent::RULES_VERSION}" ],
    "a text that is a digit only beyond base 10" => %w[a a],
    "a text with the digit 9" => [ "9", 9 ]
  }.each do |name, (sent, client)|
    context "with #{name} as the rules version" do
      let(:body) { { rules_version: sent, events: [ note ] } }

      before { request!(headers) }

      it "answers 409 naming the client's version" do
        expect([ response.status, json.dig("error", "details", "client") ]).to eq([ 409, client ])
      end
    end
  end

  context "with a rules version that is not a number" do
    let(:body) { { rules_version: "two", events: [ note ] } }

    before { request!(headers) }

    it "answers 409 with the version as sent" do
      expect([ response.status, json.dig("error", "details") ]).to eq([ 409, { "server" => version, "client" => "two" } ])
    end
  end

  [ [ "without a rules version", { events: [] } ], [ "with an empty rules version", { rules_version: "", events: [] } ] ].each do |name, given|
    context name do
      let(:body) { given }

      before { request!(headers) }

      it "answers 422 rules_version_required" do
        expect([ response.status, json ]).to eq([ 422, error_body("rules_version_required", "rules_version is required") ])
      end
    end
  end

  context "without a rules version on a finished game with a batch too large" do
    let(:game) { create(:game, result: "draw") }
    let(:body) { { events: Array.new(501) { |index| note.merge(client_id: "c#{index}") } } }

    before { request!(headers) }

    it "names the missing rules version first" do
      expect(json.dig("error", "code")).to eq("rules_version_required")
    end
  end

  context "with more than 500 events" do
    let(:game) { create(:game, result: "draw") }
    let(:body) { { rules_version: version, events: Array.new(501) { |index| note.merge(client_id: "c#{index}") } } }

    before { request!(headers) }

    it "answers 422 batch_too_large with the limit, before the game state" do
      expect([ response.status, json ]).to eq([ 422, error_body("batch_too_large", "A batch holds at most 500 events", { "limit" => 500 }) ])
    end
  end

  context "with exactly 500 events" do
    let(:body) { { rules_version: version, events: Array.new(500) { |index| note.merge(client_id: "c#{index}") } } }

    before { request!(headers) }

    it "saves them" do
      expect([ response.status, journal.count ]).to eq([ 200, 500 ])
    end
  end

  context "without events" do
    let(:body) { { rules_version: version } }

    before { request!(headers) }

    it "answers an empty list" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => [] } ])
    end
  end

  context "with events sent as an object" do
    let(:body) { { rules_version: version, events: note } }

    before { request!(headers) }

    it "answers 422 batch_invalid" do
      expect([ response.status, json ]).to eq([ 422, error_body("batch_invalid", "events must be an array") ])
    end

    it "saves nothing" do
      expect(journal.count).to eq(0)
    end
  end

  context "with events sent as text" do
    let(:body) { { rules_version: version, events: "c1" } }

    before { request!(headers) }

    it "answers 422 batch_invalid" do
      expect([ response.status, json.dig("error", "code") ]).to eq([ 422, "batch_invalid" ])
    end
  end

  context "with events holding an element that is not an object" do
    let(:body) { { rules_version: version, events: [ "c1" ] } }

    before { request!(headers) }

    it "answers 422 batch_invalid" do
      expect([ response.status, json ]).to eq([ 422, error_body("batch_invalid", "events must be an array of objects") ])
    end
  end

  context "with more than 500 elements that are not objects" do
    let(:body) { { rules_version: version, events: Array.new(501) { |index| "c#{index}" } } }

    before { request!(headers) }

    it "names the batch size first" do
      expect(json.dig("error", "code")).to eq("batch_too_large")
    end
  end

  context "with events holding a valid event and a number" do
    let(:body) { { rules_version: version, events: [ note, 42 ] } }

    before { request!(headers) }

    it "answers 422 batch_invalid" do
      expect([ response.status, json.dig("error", "code") ]).to eq([ 422, "batch_invalid" ])
    end

    it "saves nothing" do
      expect(journal.count).to eq(0)
    end
  end

  context "with events sent as null" do
    let(:body) { { rules_version: version, events: nil } }

    before { request!(headers) }

    it "answers an empty list" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => [] } ])
    end
  end

  context "when a batch with a client id sent as a number is retried" do
    let(:body) { { rules_version: version, events: [ note.merge(client_id: 5) ] } }

    before do
      2.times { request!(headers) }
    end

    it "answers 200 with the client id as stored" do
      expect([ response.status, json ]).to eq([ 200, { "saved" => [ "5" ] } ])
    end

    it "saves it once" do
      expect(journal.pluck(:client_id)).to eq([ "5" ])
    end
  end

  context "with a client id sent both as a number and as text" do
    let(:body) { { rules_version: version, events: [ note.merge(client_id: 5), note.merge(client_id: "5", text: "again") ] } }

    before { request!(headers) }

    it "saves it once and lists it once" do
      expect([ json, journal.pluck(:text) ]).to eq([ { "saved" => [ "5" ] }, [ "hello" ] ])
    end
  end

  context "when one event of the batch is invalid" do
    let(:body) { { rules_version: version, events: [ note, left, note.merge(client_id: "c3", kind: "bogus", target_seats: [ 11 ]) ] } }

    before { request!(headers) }

    it "answers 422 event_invalid naming the event, its index and the errors" do
      expect([ response.status, json ])
        .to eq([ 422, error_body("event_invalid", "Validation failed: Kind is not included in the list, Target seats is invalid",
                                 { "client_id" => "c3", "index" => 2, "errors" => { "kind" => [ "inclusion" ], "target_seats" => [ "invalid" ] } }) ])
    end

    it "saves nothing of the batch" do
      expect([ journal.count, seat_two.reload.status ]).to eq([ 0, "alive" ])
    end
  end

  context "with an event without a client id" do
    let(:body) { { rules_version: version, events: [ note.except(:client_id) ] } }

    before { request!(headers) }

    it "answers 422 event_invalid with the client id blank" do
      expect([ response.status, json.dig("error", "details") ]).to eq([ 422, { "client_id" => nil, "index" => 0, "errors" => { "client_id" => [ "blank" ] } } ])
    end
  end

  context "with a client id longer than 64 characters" do
    let(:body) { { rules_version: version, events: [ note.merge(client_id: "x" * 65) ] } }

    before { request!(headers) }

    it "answers 422 too_long" do
      expect(json.dig("error", "details", "errors")).to eq("client_id" => [ "too_long" ])
    end
  end

  {
    "a best move with no actor" => [ { kind: "best_move", target_seats: [ 1, 2, 3 ] }, { "actor_seat" => [ "blank" ] } ],
    "a best move by an empty seat" => [ { kind: "best_move", actor_seat: 7, target_seats: [ 1, 2, 3 ] }, { "actor_seat" => [ "not_seated" ] } ],
    "roles for an empty seat" => [ { kind: "roles", phase: "deal", metadata: { roles: { "2" => "don", "7" => nil } } }, { "metadata" => [ "not_seated" ] } ],
    "roles with an unknown role" => [ { kind: "roles", phase: "deal", metadata: { roles: { "2" => "nobody" } } }, { "metadata" => [ "invalid" ] } ],
    "previous roles that are text" => [ { kind: "roles", phase: "deal", metadata: { roles: { "2" => "don" }, previous_roles: "x" } }, { "metadata" => [ "invalid" ] } ],
    "previous roles for an empty seat" => [ { kind: "roles", phase: "deal", metadata: { roles: { "2" => "don" }, previous_roles: { "7" => "don" } } }, { "metadata" => [ "not_seated" ] } ],
    "previous roles with an unknown role" => [ { kind: "roles", phase: "deal", metadata: { roles: { "2" => "don" }, previous_roles: { "2" => "nobody" } } }, { "metadata" => [ "invalid" ] } ],
    "a departure of an empty seat" => [ { kind: "player_left", target_seats: [ 7 ], metadata: { reason: "killed" } }, { "target_seats" => [ "not_seated" ] } ],
    "a return of an empty seat" => [ { kind: "player_restored", target_seats: [ 7 ] }, { "target_seats" => [ "not_seated" ] } ]
  }.each do |name, (given, errors)|
    context "with #{name}" do
      let!(:unseated) { create(:game_participation, game:, seat: nil, role_code: nil) }
      let(:body) { { rules_version: version, events: [ note.merge(text: nil, **given) ] } }

      before { request!(headers) }

      it "answers 422 event_invalid with the field" do
        expect([ response.status, json.dig("error", "details") ]).to eq([ 422, { "client_id" => "c1", "index" => 0, "errors" => errors } ])
      end

      it "writes nothing" do
        expect([ journal.count, unseated.reload.best_move_seats, seat_two.reload.slice(:status, :role_code) ])
          .to eq([ 0, nil, { "status" => "alive", "role_code" => nil } ])
      end
    end
  end

  context "when the shared write refuses an event outside validation" do
    before do
      allow(SyncProtocolEventService).to receive(:apply).and_raise(ActiveRecord::RecordNotFound, "Couldn't find GameParticipation")
      request!(headers)
    end

    it "answers 422 event_invalid with a base refusal" do
      expect([ response.status, json ])
        .to eq([ 422, error_body("event_invalid", "Couldn't find GameParticipation", { "client_id" => "c1", "index" => 0, "errors" => { "base" => [ "rejected" ] } }) ])
    end
  end

  context "with an unknown slug" do
    let(:slug) { "no-such-game" }

    before { request!(headers) }

    it "answers 404 with the not_found error" do
      expect([ response.status, json ]).to eq([ 404, error_body("not_found", "Not found") ])
    end
  end
  describe "one writer per game" do
    let_it_be(:other_token) { create(:api_token, user: create(:user, :judge, player: create(:player, name: "Анна")), name: "Tablet") }

    let(:other) { GameWriter::Sender.api(other_token) }

    context "when the game never had a writer" do
      before { post_events(note) }

      it "claims the game for the token" do
        expect(game.reload.game_writer.api_token).to eq(api_token)
      end
    end

    context "when another writer leads" do
      before do
        create(:game_writer, game:, user: other_token.user, web_id: "w1", claimed_at: Time.utc(2026, 12, 2, 17, 58, 40))
        post_events(note)
      end

      it "answers 409 writer_conflict with the writer" do
        expect([ response.status, json ])
          .to eq([ 409, error_body("writer_conflict", "Another writer leads this game",
                                   { "writer" => { "kind" => "web", "user" => "Анна", "claimed_at" => "2026-12-02T17:58:40.000Z", "you" => false } }) ])
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when a retry arrives after a take over" do
      before do
        post_events(note)
        GameWriterService.new(game, other).claim!(take_over: true)
        post_events(note)
      end

      it "answers 200: the retry changes nothing" do
        expect([ response.status, json ]).to eq([ 200, { "saved" => %w[c1] } ])
      end
    end

    context "when the old writer writes something new after a take over and a release" do
      before do
        post_events(note)
        GameWriterService.new(game, other).claim!(take_over: true)
        GameWriterService.new(game, other).release!
        post_events(left)
      end

      it "refuses the implicit claim with the released writer" do
        expect([ response.status, json.dig("error", "code"), json.dig("error", "details", "writer", "device"), json.dig("error", "details", "writer").key?("released_at") ])
          .to eq([ 409, "writer_conflict", "Tablet", true ])
      end
    end

    context "when the game is finished and another writer leads" do
      before do
        create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)
        game.update!(result: "draw")
        post_events(note)
      end

      it "names the finished game first" do
        expect(json.dig("error", "code")).to eq("game_finished")
      end
    end

    context "when another writer leads and the finish is outdated" do
      let(:body) { { rules_version: version, finishes_count: 0, events: [ finish ] } }

      before do
        create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)
        %w[peace_victory in_progress].each { |result| game.update!(result:) }
        request!(headers)
      end

      it "names the writer first" do
        expect(json.dig("error", "code")).to eq("writer_conflict")
      end
    end

    context "when another writer leads and the rules version differs" do
      before do
        create(:game_writer, :api, game:, user: other_token.user, api_token: other_token)
        post_events(note, rules_version: version + 1)
      end

      it "names the rules version first" do
        expect(json.dig("error", "code")).to eq("rules_version_mismatch")
      end
    end
  end
end
