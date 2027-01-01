require "rails_helper"

RSpec.describe "API v1: game events" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }
  let_it_be(:game, refind: true, reload: false) { create(:game) }
  let_it_be(:deal) do
    create(:game_protocol_event, game:, position: 1, client_id: "9b4e8c1e", action_id: "6f1d0a52", kind: "deal", phase: "deal",
                                 day_number: 0, actor_seat: nil, target_seats: [ 7 ], text: "Отстрел 3-6-9",
                                 metadata: { "mode" => "dynamic", "shot" => 3 }, created_at: Time.utc(2026, 12, 2, 18, 4, 11.532r))
  end
  let_it_be(:other_game_event) { create(:game_protocol_event, position: 2) }
  let_it_be(:note, refind: true, reload: false) do
    create(:game_protocol_event, game:, position: 3, client_id: "1d7c", action_id: "a1b2", kind: "note", phase: "day",
                                 day_number: 1, actor_seat: 4, text: "Подозревает 5", created_at: Time.utc(2026, 12, 2, 18, 10))
  end
  let_it_be(:foul, refind: true, reload: false) do
    create(:game_protocol_event, game:, position: 2, client_id: "2e8d", action_id: "a1b3", kind: "foul", phase: "day",
                                 day_number: 1, target_seats: [ 5 ], created_at: Time.utc(2026, 12, 2, 18, 9))
  end

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }
  let(:slug) { game.slug }

  def request!(request_headers)
    get events_api_v1_game_path(slug), headers: request_headers
  end

  it_behaves_like "an API v1 endpoint behind a token"

  context "with a valid token" do
    before { request!(headers) }

    it "answers 200" do
      expect(response).to have_http_status(:ok)
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end

    it "carries an ETag built from the rules version, the result, the number of finishes and the client ids in order" do
      key = ActiveSupport::Cache.expand_cache_key([ GameProtocolEvent::RULES_VERSION, "in_progress", 0, %w[9b4e8c1e 2e8d 1d7c].to_json ])
      expect(response.headers["ETag"]).to eq(%(W/"#{ActiveSupport::Digest.hexdigest(key)}"))
    end

    it "returns the rules version, the result and the number of finishes beside the journal" do
      expect(json.except("events"))
        .to eq("rules_version" => GameProtocolEvent::RULES_VERSION, "result" => "in_progress", "finishes_count" => 0)
    end

    it "orders the game's events by position" do
      expect(json["events"].pluck("client_id")).to eq(%w[9b4e8c1e 2e8d 1d7c])
    end

    it "describes an event with every field and the time in UTC with milliseconds" do
      expect(json["events"].first).to eq(
        "position" => 1,
        "client_id" => "9b4e8c1e",
        "action_id" => "6f1d0a52",
        "kind" => "deal",
        "phase" => "deal",
        "day_number" => 0,
        "actor_seat" => nil,
        "target_seats" => [ 7 ],
        "text" => "Отстрел 3-6-9",
        "metadata" => { "mode" => "dynamic", "shot" => 3 },
        "created_at" => "2026-12-02T18:04:11.532Z"
      )
    end

    it "describes an event with an actor and no metadata" do
      expect(json["events"].last).to include("position" => 3, "actor_seat" => 4, "target_seats" => [], "metadata" => {},
                                             "created_at" => "2026-12-02T18:10:00.000Z")
    end
  end

  context "with a number of finishes, which only a write takes" do
    before { get events_api_v1_game_path(slug, finishes_count: "one"), headers: }

    it "ignores it" do
      expect(response).to have_http_status(:ok)
    end
  end

  context "when the application runs in another time zone" do
    around { |example| Time.use_zone("Europe/Moscow") { example.run } }

    before { request!(headers) }

    it "still gives the event time in UTC" do
      expect(json["events"].first["created_at"]).to eq("2026-12-02T18:04:11.532Z")
    end
  end

  context "with the finish of a game" do
    before do
      create(:game_protocol_event, game:, position: 4, client_id: "end", kind: "game_finished", metadata: { "result" => "draw" })
      game.update!(result:)
      request!(headers)
    end

    context "when the game is finished" do
      let(:result) { "draw" }

      it "returns it" do
        expect(json["events"].pluck("client_id")).to eq(%w[9b4e8c1e 2e8d 1d7c end])
      end
    end

    context "when the result was reset since" do
      let(:result) { "in_progress" }

      it "leaves it out" do
        expect(json["events"].pluck("client_id")).to eq(%w[9b4e8c1e 2e8d 1d7c])
      end
    end
  end

  context "with a game without a journal" do
    let_it_be(:empty_game) { create(:game, result: "draw") }
    let(:slug) { empty_game.slug }

    before { request!(headers) }

    it "returns an empty journal" do
      expect(json).to eq("rules_version" => GameProtocolEvent::RULES_VERSION, "result" => "draw", "finishes_count" => 0, "events" => [])
    end
  end

  context "with an unknown slug" do
    let(:slug) { "no-such-game" }

    before { request!(headers) }

    it "answers 404 with the not_found error" do
      expect([ response.status, json ]).to eq([ 404, { "error" => { "code" => "not_found", "message" => "Not found", "details" => {} } } ])
    end
  end

  describe "ETag" do
    let!(:etag) do
      request!(headers)
      response.headers["ETag"]
    end

    context "when the journal has not changed" do
      before { request!(headers.merge("If-None-Match" => etag)) }

      it "answers 304 without a body" do
        expect([ response.status, response.body ]).to eq([ 304, "" ])
      end

      it "forbids caching" do
        expect(response.headers["Cache-Control"]).to eq("private, no-store")
      end
    end

    context "with another ETag" do
      before { request!(headers.merge("If-None-Match" => '"stale"')) }

      it "answers 200 with the journal" do
        expect([ response.status, json["events"].size ]).to eq([ 200, 3 ])
      end
    end

    context "when the last action is undone and a new event takes its position" do
      before do
        note.destroy!
        create(:game_protocol_event, game:, position: 3, client_id: "3f9e")
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with a new ETag" do
        expect([ response.status, response.headers["ETag"] == etag ]).to eq([ 200, false ])
      end
    end

    context "when an event is deleted from the middle" do
      before do
        foul.destroy!
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with a new ETag" do
        expect([ response.status, response.headers["ETag"] == etag ]).to eq([ 200, false ])
      end
    end

    context "when the events are reordered" do
      before do
        game.game_protocol_events.find_by!(client_id: "2e8d").update_columns(position: 10)
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with a new ETag" do
        expect([ response.status, response.headers["ETag"] == etag ]).to eq([ 200, false ])
      end
    end

    context "when the client ids change but join to the same text" do
      before do
        game.game_protocol_events.find_by!(client_id: "2e8d").update_columns(client_id: "2e8d/1d7c")
        game.game_protocol_events.find_by!(client_id: "1d7c").destroy!
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with a new ETag" do
        expect([ response.status, response.headers["ETag"] == etag ]).to eq([ 200, false ])
      end
    end

    context "when the result changes" do
      before do
        game.update!(result: "mafia_victory")
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with a new ETag" do
        expect([ response.status, response.headers["ETag"] == etag ]).to eq([ 200, false ])
      end
    end

    context "when the game was finished and its result reset" do
      before do
        %w[mafia_victory in_progress].each { |result| game.update!(result:) }
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with the new number of finishes" do
        expect([ response.status, json.slice("result", "finishes_count") ]).to eq([ 200, { "result" => "in_progress", "finishes_count" => 1 } ])
      end
    end

    context "when the rules version changes" do
      before do
        stub_const("GameProtocolEvent::RULES_VERSION", GameProtocolEvent::RULES_VERSION + 1)
        request!(headers.merge("If-None-Match" => etag))
      end

      it "answers 200 with a new ETag" do
        expect([ response.status, response.headers["ETag"] == etag ]).to eq([ 200, false ])
      end
    end

    context "when only the update time changes" do
      before do
        game.game_protocol_events.update_all(updated_at: 1.hour.from_now)
        game.touch
        request!(headers.merge("If-None-Match" => etag))
      end

      it "still answers 304" do
        expect(response).to have_http_status(:not_modified)
      end
    end

    context "when another game's journal changes" do
      before do
        create(:game_protocol_event, position: 5)
        request!(headers.merge("If-None-Match" => etag))
      end

      it "still answers 304" do
        expect(response).to have_http_status(:not_modified)
      end
    end
  end
end
