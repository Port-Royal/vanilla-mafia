require "rails_helper"

RSpec.describe "Judge live protocol: taking over and reading the journal" do
  let_it_be(:judge) { create(:user, :judge, player: create(:player, name: "Анна")) }
  let_it_be(:token) { create(:api_token, user: judge, name: "Pixel 8 стол 1") }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let(:current_user) { judge }
  let(:writer_id) { "web-writer-1" }
  let(:now) { Time.utc(2026, 12, 2, 18, 22) }
  let(:judges) { [] }

  before do
    travel_to now
    allow(LiveProtocolChannel).to receive(:broadcast_to) { |_target, payload| judges << payload }
    sign_in current_user
  end

  describe "POST /judge/protocols/:id/live/writer" do
    let(:take_over) { -> { post live_writer_judge_protocol_path(game), params: { writer_id:, take_over: true }, as: :json } }
    let(:claim) { -> { post live_writer_judge_protocol_path(game), params: { writer_id:, take_over: false }, as: :json } }

    context "when MafHost leads" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token: token)
        take_over.call
      end

      it "answers with this browser as the writer" do
        expect([ response.status, response.parsed_body ])
          .to eq([ 200, { "writer" => { "kind" => "web", "user" => "Анна", "claimed_at" => "2026-12-02T18:22:00.000Z", "web_id" => "web-writer-1", "user_id" => judge.id } } ])
      end

      it "makes this browser the writer" do
        expect(game.reload.game_writer.slice(:web_id, :api_token_id).symbolize_keys).to eq(web_id: "web-writer-1", api_token_id: nil)
      end

      it "tells the judges" do
        expect(judges.map { |payload| payload[:scope] }).to eq([ "writer" ])
      end
    end

    context "with a take over sent as a form" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token: token)
        post live_writer_judge_protocol_path(game), params: { writer_id:, take_over: "true" }
      end

      it "reads the flag and takes the game over" do
        expect([ response.status, game.reload.game_writer.web_id ]).to eq([ 200, writer_id ])
      end
    end

    context "with a plain claim while MafHost leads" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token: token, claimed_at: now)
        claim.call
      end

      it "answers 409 with the writer" do
        expect([ response.status, response.parsed_body.dig("writer", "device") ]).to eq([ 409, "Pixel 8 стол 1" ])
      end

      it "keeps MafHost the writer" do
        expect(game.reload.game_writer.api_token).to eq(token)
      end
    end

    context "with a plain claim of a game another writer released" do
      before do
        create(:game_writer, :api, :released, game:, user: judge, api_token: token)
        claim.call
      end

      it "claims it" do
        expect([ response.status, game.reload.game_writer.web_id ]).to eq([ 200, "web-writer-1" ])
      end
    end

    context "with a plain claim naming the last claim the page knows of" do
      before do
        create(:game_writer, :api, :released, game:, user: judge, api_token: token, claimed_at: now)
        post live_writer_judge_protocol_path(game), params: { writer_id:, take_over: false, last_claimed_at: }, as: :json
      end

      context "when it is the last one" do
        let(:last_claimed_at) { "2026-12-02T18:22:00.000Z" }

        it "claims it" do
          expect([ response.status, game.reload.game_writer.web_id ]).to eq([ 200, "web-writer-1" ])
        end
      end

      context "when another writer claimed and released the game since" do
        let(:last_claimed_at) { "2026-12-02T17:00:00.000Z" }

        it "answers 409 with the writer the page missed" do
          expect([ response.status, response.parsed_body.dig("writer", "claimed_at") ]).to eq([ 409, "2026-12-02T18:22:00.000Z" ])
        end
      end
    end

    context "when the game never had a writer" do
      before { take_over.call }

      it "claims it" do
        expect([ response.status, game.reload.game_writer.web_id ]).to eq([ 200, "web-writer-1" ])
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      context "when the game is free" do
        before { take_over.call }

        it "answers 409 with the number of finishes and claims nothing" do
          expect([ response.status, response.parsed_body, game.reload.game_writer ]).to eq([ 409, { "finishes_count" => 0 }, nil ])
        end
      end

      context "when MafHost leads" do
        before do
          create(:game_writer, :api, game:, user: judge, api_token: token)
          claim.call
        end

        it "answers 409 with the number of finishes, not the writer" do
          expect([ response.status, response.parsed_body ]).to eq([ 409, { "finishes_count" => 0 } ])
        end
      end
    end

    context "without a writer id" do
      let(:writer_id) { "" }

      before { take_over.call }

      it "answers 422 and claims nothing" do
        expect([ response.status, game.reload.game_writer ]).to eq([ 422, nil ])
      end
    end

    context "with a writer id that is too long" do
      let(:writer_id) { "x" * 65 }

      before { take_over.call }

      it "answers 422 and claims nothing" do
        expect([ response.status, game.reload.game_writer ]).to eq([ 422, nil ])
      end
    end

    context "for a user without the protocol grant" do
      let(:current_user) { create(:user) }

      before { take_over.call }

      it "answers 404 and claims nothing" do
        expect([ response.status, game.reload.game_writer ]).to eq([ 404, nil ])
      end
    end

    context "when the live protocol is off" do
      before do
        toggle.update!(enabled: false)
        take_over.call
      end

      it "answers 404 and claims nothing" do
        expect([ response.status, game.reload.game_writer ]).to eq([ 404, nil ])
      end
    end
  end

  describe "GET /judge/protocols/:id/live/journal" do
    let!(:seat) { create(:game_participation, game:, seat: 2, role_code: nil, player: create(:player, name: "Мила")) }
    let!(:event) { create(:game_protocol_event, game:, client_id: "c1", position: 1) }

    context "with a writer" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token: token, claimed_at: now)
        get live_journal_judge_protocol_path(game), as: :json
      end

      it "answers with the players, the events and the writer as the page replays them" do
        expect(response.parsed_body).to eq(
          "players" => [ { "seat" => 2, "name" => "Мила", "role_code" => nil, "status" => "alive" } ],
          "events" => JSON.parse([ event ].to_json),
          "writer" => { "kind" => "api_token", "device" => "Pixel 8 стол 1", "user" => "Анна", "claimed_at" => "2026-12-02T18:22:00.000Z" },
          "finished" => false,
          "finishes_count" => 0
        )
      end

      it "forbids caching" do
        expect(response.headers["Cache-Control"]).to include("no-store")
      end
    end

    context "with the events out of order" do
      let!(:first) { create(:game_protocol_event, game:, client_id: "c0", position: 0) }

      before { get live_journal_judge_protocol_path(game), as: :json }

      it "orders them by position" do
        expect(response.parsed_body["events"].pluck("client_id")).to eq(%w[c0 c1])
      end
    end

    context "with the finish from before the result was reset" do
      before do
        create(:game_protocol_event, game:, position: 2, kind: "game_finished", metadata: { "result" => "draw" })
        get live_journal_judge_protocol_path(game), as: :json
      end

      it "leaves the finish out" do
        expect(response.parsed_body["events"].pluck("client_id")).to eq([ "c1" ])
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      before do
        create(:game_writer, game:, user: judge, web_id: "w1")
        get live_journal_judge_protocol_path(game), as: :json
      end

      it "hands over no writer and says the game is finished" do
        expect(response.parsed_body.slice("writer", "finished")).to eq("writer" => nil, "finished" => true)
      end
    end

    context "when the result was reset" do
      before do
        %w[draw in_progress].each { |result| game.update!(result:) }
        get live_journal_judge_protocol_path(game), as: :json
      end

      it "says how many times the game was finished" do
        expect(response.parsed_body.slice("finished", "finishes_count")).to eq("finished" => false, "finishes_count" => 1)
      end
    end

    context "when the live protocol is off" do
      before do
        toggle.update!(enabled: false)
        get live_journal_judge_protocol_path(game), as: :json
      end

      it "answers 404" do
        expect(response.status).to eq(404)
      end
    end
  end
end
