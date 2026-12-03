require "rails_helper"

RSpec.describe "API v1: the writer of a game" do
  let_it_be(:judge) { create(:user, :judge, player: create(:player, name: "Mr. Wolf")) }
  let_it_be(:api_token) { create(:api_token, user: judge, name: "Pixel 8 стол 1") }
  let_it_be(:other_token) { create(:api_token, user: create(:user, :judge, player: create(:player, name: "Анна")), name: "Tablet") }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }
  let(:slug) { game.slug }
  let(:now) { Time.utc(2026, 12, 2, 18, 0, 2) }
  let(:writer) { game.reload.game_writer }
  let(:mine) { { "kind" => "api_token", "device" => "Pixel 8 стол 1", "user" => "Mr. Wolf", "claimed_at" => "2026-12-02T18:00:02.000Z", "you" => true } }
  let(:take_over) { false }
  let(:judges) { [] }

  before do
    travel_to now
    allow(LiveProtocolChannel).to receive(:broadcast_to) { |_target, payload| judges << payload }
  end

  describe "POST /api/v1/games/:slug/writer" do
    def request!(request_headers)
      post writer_api_v1_game_path(slug), params: { take_over: }, headers: request_headers, as: :json
    end

    it_behaves_like "an API v1 endpoint behind a token"

    context "with an unknown game" do
      let(:slug) { "missing" }

      before { request!(headers) }

      it "answers 404" do
        expect(json.dig("error", "code")).to eq("not_found")
      end
    end

    context "when the game never had a writer" do
      before { request!(headers) }

      it "answers 200 with the sender as the writer" do
        expect([ response.status, json ]).to eq([ 200, { "writer" => mine } ])
      end

      it "claims the game for the token" do
        expect(writer.api_token).to eq(api_token)
      end

      it "tells the judges" do
        expect(judges.map { |payload| payload[:scope] }).to eq([ "writer" ])
      end

      it "forbids caching" do
        expect(response.headers["Cache-Control"]).to eq("private, no-store")
      end
    end

    context "without a body" do
      before { post writer_api_v1_game_path(slug), headers: }

      it "claims a free game" do
        expect([ response.status, writer.api_token ]).to eq([ 200, api_token ])
      end
    end

    context "when the sender already leads" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token:, claimed_at: now - 1.hour)
        request!(headers)
      end

      it "answers 200 and keeps the claim" do
        expect([ response.status, json.dig("writer", "claimed_at") ]).to eq([ 200, "2026-12-02T17:00:02.000Z" ])
      end
    end

    context "when another writer leads" do
      before do
        create(:game_writer, game:, user: other_token.user, web_id: "w1", claimed_at: Time.utc(2026, 12, 2, 17, 58, 40))
        request!(headers)
      end

      it "answers 409 writer_conflict with the writer" do
        expect([ response.status, json ]).to eq([ 409, { "error" => { "code" => "writer_conflict", "message" => "Another writer leads this game",
                                                                      "details" => { "writer" => { "kind" => "web", "user" => "Анна", "claimed_at" => "2026-12-02T17:58:40.000Z", "you" => false } } } } ])
      end

      it "keeps the writer" do
        expect(writer.web_id).to eq("w1")
      end

      context "with a take over" do
        let(:take_over) { true }

        it "answers 200 with the sender as the writer" do
          expect([ response.status, json ]).to eq([ 200, { "writer" => mine } ])
        end

        it "is the same on a retry" do
          request!(headers)

          expect([ response.status, json ]).to eq([ 200, { "writer" => mine } ])
        end
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      context "when the game is free" do
        before { request!(headers) }

        it "answers 409 game_finished with the result" do
          expect([ response.status, json ]).to eq([ 409, { "error" => { "code" => "game_finished", "message" => "The game is finished", "details" => { "result" => "draw" } } } ])
        end

        it "claims nothing and tells nobody" do
          expect([ writer, judges ]).to eq([ nil, [] ])
        end
      end

      context "when another writer leads" do
        before do
          create(:game_writer, game:, user: other_token.user, web_id: "w1")
          request!(headers)
        end

        it "answers 409 game_finished, not writer_conflict" do
          expect([ response.status, json.dig("error", "code") ]).to eq([ 409, "game_finished" ])
        end
      end

      context "when the sender already leads" do
        before do
          create(:game_writer, :api, game:, user: judge, api_token:, claimed_at: now - 1.hour)
          request!(headers)
        end

        it "answers 200: nothing new" do
          expect(response.status).to eq(200)
        end
      end
    end

    context "when another writer took over in between a retry" do
      before do
        request!(headers)
        GameWriterService.new(game, GameWriter::Sender.api(other_token)).claim!(take_over: true)
        request!(headers)
      end

      it "answers 409 writer_conflict, which the client must learn" do
        expect([ response.status, json.dig("error", "details", "writer", "device") ]).to eq([ 409, "Tablet" ])
      end
    end

    context "when another writer released the game" do
      before do
        create(:game_writer, :released, game:, user: other_token.user, web_id: "w1")
        request!(headers)
      end

      it "claims it without a take over" do
        expect([ response.status, json ]).to eq([ 200, { "writer" => mine } ])
      end
    end

    context "with a take over given as text" do
      let(:take_over) { "true" }

      before do
        create(:game_writer, game:, user: other_token.user, web_id: "w1")
        request!(headers)
      end

      it "takes over" do
        expect(response.status).to eq(200)
      end
    end
  end

  describe "DELETE /api/v1/games/:slug/writer" do
    def request!(request_headers)
      delete writer_api_v1_game_path(slug), headers: request_headers
    end

    it_behaves_like "an API v1 endpoint behind a token"

    context "when the sender leads" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token:)
        request!(headers)
      end

      it "answers 204 and keeps the released claim on record" do
        expect([ response.status, response.body, writer.api_token, writer.released_at ]).to eq([ 204, "", api_token, now ])
      end

      it "shows the released claim" do
        get api_v1_game_path(slug), headers: headers

        expect(json["writer"]).to eq(mine.merge("released_at" => "2026-12-02T18:00:02.000Z"))
      end
    end

    context "when another writer leads" do
      before do
        create(:game_writer, game:, user: other_token.user, web_id: "w1")
        request!(headers)
      end

      it "answers 204 and changes nothing" do
        expect([ response.status, writer.web_id, writer.released_at ]).to eq([ 204, "w1", nil ])
      end
    end

    context "when the game never had a writer" do
      before { request!(headers) }

      it "answers 204" do
        expect([ response.status, game.reload.game_writer ]).to eq([ 204, nil ])
      end
    end

    context "with an unknown game" do
      let(:slug) { "missing" }

      before { request!(headers) }

      it "answers 404" do
        expect(json.dig("error", "code")).to eq("not_found")
      end
    end
  end
end
