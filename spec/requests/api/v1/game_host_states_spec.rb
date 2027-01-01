require "rails_helper"

RSpec.describe "API v1: the host state of a game" do
  let_it_be(:judge) { create(:user, :judge, player: create(:player, name: "Mr. Wolf")) }
  let_it_be(:api_token) { create(:api_token, user: judge, name: "Pixel 8 стол 1") }
  let_it_be(:other_token) { create(:api_token, user: create(:user, :judge, player: create(:player, name: "Анна")), name: "Tablet") }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }
  let(:slug) { game.slug }
  let(:now) { Time.utc(2026, 12, 2, 18, 20, 31.41r) }
  let(:version) { GameProtocolEvent::RULES_VERSION }
  let(:timer) { { mode: "speech", remaining_ms: 42_000, total_ms: 60_000, running: true } }
  let(:sent_at) { "2026-12-02T18:20:31.250Z" }
  let(:body) { { rules_version: version, phase: "day", timer:, speaker_seat: 7, sent_at: } }
  let(:stored) { game.reload.game_host_state }
  let(:viewers) { [] }
  let(:judges) { [] }
  let(:applied_state) do
    { "phase" => "day", "timer" => timer.stringify_keys, "speaker_seat" => 7, "sent_at" => "2026-12-02T18:20:31.250Z", "received_at" => "2026-12-02T18:20:31.410Z" }
  end

  def request!(request_headers)
    put host_state_api_v1_game_path(slug), params: body, headers: request_headers, as: :json
  end

  def error_body(code, message, details = {})
    { "error" => { "code" => code, "message" => message, "details" => details } }
  end

  before do
    travel_to now, with_usec: true
    allow(GameProtocolChannel).to receive(:broadcast_to) { |_target, payload| viewers << payload }
    allow(LiveProtocolChannel).to receive(:broadcast_to) { |_target, payload| judges << payload }
  end

  it_behaves_like "an API v1 endpoint behind a token"

  context "without access" do
    before { request!("Authorization" => "Bearer #{create(:api_token).value}") }

    it "stores nothing" do
      expect(stored).to be_nil
    end
  end

  context "with an unknown game" do
    let(:slug) { "missing" }

    before { request!(headers) }

    it "answers 404" do
      expect([ response.status, json.dig("error", "code") ]).to eq([ 404, "not_found" ])
    end
  end

  context "when the game never had a host state" do
    before { request!(headers) }

    it "answers 200 with the applied state and the receipt time" do
      expect([ response.status, json ]).to eq([ 200, { "applied" => true, "host_state" => applied_state } ])
    end

    it "stores the state with its writer" do
      expect([ stored.phase, stored.timer, stored.speaker_seat, stored.api_token, stored.received_at ]).to eq([ "day", timer.stringify_keys, 7, api_token, now ])
    end

    it "broadcasts the phase, the timer and the speaker to the overlay" do
      expect(viewers).to eq([ { scope: "host_state", phase: "day", timer: timer.stringify_keys, speaker_seat: 7, age_ms: 0 } ])
    end

    it "claims the game for the token" do
      expect(game.reload.game_writer.api_token).to eq(api_token)
    end

    it "tells the judges of the claim only, not of a journal change" do
      expect(judges.pluck(:scope)).to eq([ "writer" ])
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end

    it "shows the state in the game details" do
      get api_v1_game_path(slug), headers: headers

      expect(json["host_state"]).to eq(applied_state)
    end
  end

  context "without a timer" do
    let(:body) { { rules_version: version, phase: "night", timer: nil, speaker_seat: nil, sent_at: } }

    before { request!(headers) }

    it "stores the phase alone" do
      expect([ response.status, stored.phase, stored.timer, stored.speaker_seat ]).to eq([ 200, "night", nil, nil ])
    end
  end

  context "when a stored timer is followed by a state without one" do
    before do
      request!(headers)
      put host_state_api_v1_game_path(slug), params: { rules_version: version, phase: "night", sent_at: "2026-12-02T18:21:00.000Z" }, headers:, as: :json
    end

    it "clears the timer and the speaker" do
      expect([ stored.phase, stored.timer, stored.speaker_seat ]).to eq([ "night", nil, nil ])
    end
  end

  context "with a timer carrying more than the contract" do
    let(:timer) { { mode: "speech", remaining_ms: 42_000, total_ms: 60_000, running: true, role: "don" } }

    before { request!(headers) }

    it "keeps only the contract's keys" do
      expect(stored.timer.keys).to eq(%w[mode remaining_ms total_ms running])
    end
  end

  context "with a newer state from the same writer" do
    before do
      request!(headers)
      travel_to now + 30.seconds, with_usec: true
      put host_state_api_v1_game_path(slug), params: body.merge(phase: "night", timer: nil, sent_at: "2026-12-02T18:21:01.250Z"), headers:, as: :json
    end

    it "applies it" do
      expect([ response.status, json["applied"], stored.phase, stored.received_at ]).to eq([ 200, true, "night", now + 30.seconds ])
    end

    it "broadcasts both" do
      expect(viewers.pluck(:phase)).to eq(%w[day night])
    end
  end

  context "when the response was lost and the state is sent again" do
    before do
      request!(headers)
      viewers.clear
      travel 5.seconds
      request!(headers)
    end

    it "answers 200 with applied false and the stored state" do
      expect([ response.status, json ]).to eq([ 200, { "applied" => false, "host_state" => applied_state } ])
    end

    it "broadcasts nothing" do
      expect(viewers).to be_empty
    end
  end

  context "when a late retry arrives after a newer state" do
    before do
      put host_state_api_v1_game_path(slug), params: body.merge(phase: "night", sent_at: "2026-12-02T18:20:40.000Z"), headers:, as: :json
      request!(headers)
    end

    it "does not roll the overlay back" do
      expect([ json["applied"], stored.phase ]).to eq([ false, "night" ])
    end
  end

  context "when the retry arrives after the game finished, a take over and a version bump" do
    let(:retry_body) { body.merge(rules_version: version + 1) }

    before do
      request!(headers)
      game.update!(result: "draw")
      put host_state_api_v1_game_path(slug), params: retry_body, headers:, as: :json
    end

    it "still answers 200 with applied false" do
      expect([ response.status, json["applied"] ]).to eq([ 200, false ])
    end
  end

  context "when another writer stored a state with a newer clock" do
    before do
      GameHostState.create!(game:, api_token: other_token, phase: "night", sent_at: Time.utc(2026, 12, 2, 19), received_at: now - 1.minute)
      create(:game_writer, :api, game:, user: other_token.user, api_token: other_token, released_at: now - 10.seconds)
      request!(headers)
    end

    it "answers 409 writer_conflict, since the sender was not the last writer" do
      expect([ response.status, json.dig("error", "code") ]).to eq([ 409, "writer_conflict" ])
    end
  end

  context "when the sender took over from a device whose clock is ahead" do
    before do
      GameHostState.create!(game:, api_token: other_token, phase: "night", sent_at: Time.utc(2026, 12, 2, 19), received_at: now - 1.minute)
      GameWriterService.new(game, GameWriter::Sender.api(api_token)).claim!(take_over: true)
      request!(headers)
    end

    it "applies the state and becomes its writer" do
      expect([ json["applied"], stored.phase, stored.api_token ]).to eq([ true, "day", api_token ])
    end
  end

  context "when another writer leads" do
    before do
      create(:game_writer, game:, user: other_token.user, web_id: "w1", claimed_at: Time.utc(2026, 12, 2, 17, 58, 40))
      request!(headers)
    end

    it "answers 409 writer_conflict with the writer" do
      expect([ response.status, json ]).to eq([ 409, error_body("writer_conflict", "Another writer leads this game",
                                                                { "writer" => { "kind" => "web", "user" => "Анна", "claimed_at" => "2026-12-02T17:58:40.000Z", "you" => false } }) ])
    end

    it "stores and broadcasts nothing" do
      expect([ stored, viewers ]).to eq([ nil, [] ])
    end
  end

  context "when the game is finished" do
    let(:game) { create(:game, result: "mafia_victory") }

    before { request!(headers) }

    it "answers 409 game_finished" do
      expect([ response.status, json ]).to eq([ 409, error_body("game_finished", "The game is finished", { "result" => "mafia_victory" }) ])
    end

    it "stores nothing" do
      expect(stored).to be_nil
    end
  end

  context "with another rules version" do
    let(:version) { GameProtocolEvent::RULES_VERSION + 1 }

    before { request!(headers) }

    it "answers 409 rules_version_mismatch" do
      expect([ response.status, json.dig("error", "code"), json.dig("error", "details") ])
        .to eq([ 409, "rules_version_mismatch", { "server" => GameProtocolEvent::RULES_VERSION, "client" => version } ])
    end
  end

  context "without a rules version" do
    let(:body) { { phase: "day", timer:, sent_at: } }

    before { request!(headers) }

    it "answers 422 rules_version_required" do
      expect([ response.status, json ]).to eq([ 422, error_body("rules_version_required", "rules_version is required") ])
    end
  end

  context "with an invalid state" do
    let(:body) { { rules_version: version, phase: "lunch", timer: { mode: "speech", remaining_ms: 70_000, total_ms: 60_000, running: true }, speaker_seat: 11 } }

    before { request!(headers) }

    it "answers 422 invalid_host_state with the error codes" do
      expect([ response.status, json.dig("error", "code"), json.dig("error", "details") ])
        .to eq([ 422, "invalid_host_state", { "errors" => { "phase" => [ "inclusion" ], "timer" => [ "invalid" ], "speaker_seat" => [ "less_than_or_equal_to" ], "sent_at" => [ "blank" ] } } ])
    end

    it "writes the message in English" do
      expect(json.dig("error", "message")).to start_with("Phase is not included in the list")
    end

    it "stores, claims and broadcasts nothing" do
      expect([ stored, game.reload.game_writer, viewers, judges ]).to eq([ nil, nil, [], [] ])
    end
  end

  context "without a phase" do
    let(:body) { { rules_version: version, timer: nil, sent_at: } }

    before { request!(headers) }

    it "answers 422 invalid_host_state" do
      expect([ response.status, json.dig("error", "details", "errors") ]).to eq([ 422, { "phase" => [ "inclusion" ] } ])
    end
  end

  context "with a timer that is not an object" do
    let(:timer) { "1:00" }

    before { request!(headers) }

    it "answers 422 invalid_host_state" do
      expect([ response.status, json.dig("error", "details", "errors") ]).to eq([ 422, { "timer" => [ "invalid" ] } ])
    end
  end

  # The contract takes sent_at as ISO-8601 text; anything else is refused, never compared with the stored clock.
  {
    "words" => "yesterday",
    "text that is not ISO-8601" => "2026-12-02 18:20:31",
    "epoch milliseconds" => 1_733_163_631_999,
    "true" => true,
    "an object" => { a: 1 },
    "a list" => [ 1 ]
  }.each do |description, value|
    context "with #{description} as sent_at" do
      let(:sent_at) { value }

      context "when the game has no host state" do
        before { request!(headers) }

        it "answers 422 invalid_host_state on sent_at" do
          expect([ response.status, json.dig("error", "code"), json.dig("error", "details", "errors") ]).to eq([ 422, "invalid_host_state", { "sent_at" => [ "invalid" ] } ])
        end

        it "stores and broadcasts nothing" do
          expect([ stored, viewers ]).to eq([ nil, [] ])
        end
      end

      context "when the same writer stored a state" do
        before do
          GameHostState.create!(game:, api_token:, phase: "night", sent_at: now, received_at: now)
          request!(headers)
        end

        it "answers 422 invalid_host_state on sent_at" do
          expect([ response.status, json.dig("error", "details", "errors") ]).to eq([ 422, { "sent_at" => [ "invalid" ] } ])
        end

        it "keeps the stored state" do
          expect([ stored.phase, stored.sent_at ]).to eq([ "night", now ])
        end
      end
    end
  end

  context "with a speaker seat outside the day" do
    let(:body) { { rules_version: version, phase: "night", timer: nil, speaker_seat: 7, sent_at: } }

    before { request!(headers) }

    it "applies the state without the seat" do
      expect([ response.status, json.dig("host_state", "speaker_seat"), stored.speaker_seat ]).to eq([ 200, nil, nil ])
    end

    it "broadcasts no seat" do
      expect(viewers).to eq([ { scope: "host_state", phase: "night", timer: nil, speaker_seat: nil, age_ms: 0 } ])
    end
  end
end
