require "rails_helper"

RSpec.describe "API v1: deleting a game action" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let!(:seat_two) { create(:game_participation, game:, seat: 2, role_code: nil, status: "voted_out") }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }
  let(:slug) { game.slug }
  let(:action_id) { "a1" }
  let(:version) { GameProtocolEvent::RULES_VERSION }
  let(:query) { { rules_version: version } }
  let(:journal) { game.game_protocol_events.order(:position) }
  let!(:kept) { create(:game_protocol_event, game:, client_id: "c0", action_id: "a0", position: 1) }
  let!(:left) do
    create(:game_protocol_event, game:, client_id: "c1", action_id: "a1", position: 2, kind: "player_left", target_seats: [ 2 ],
                                 metadata: { "reason" => "voted" })
  end

  def request!(request_headers)
    delete action_api_v1_game_path(slug, action_id), params: query, headers: request_headers
  end

  def error_body(code, message, details = {})
    { "error" => { "code" => code, "message" => message, "details" => details } }
  end

  it_behaves_like "an API v1 endpoint behind a token"

  context "without access" do
    before { request!("Authorization" => "Bearer #{create(:api_token).value}") }

    it "deletes nothing" do
      expect(journal.count).to eq(2)
    end
  end

  context "with the last action" do
    before { request!(headers) }

    it "answers 204 without a body" do
      expect([ response.status, response.body ]).to eq([ 204, "" ])
    end

    it "deletes its events only" do
      expect(journal.to_a).to eq([ kept ])
    end

    it "reverts the outcome through the shared delete" do
      expect(seat_two.reload.status).to eq("alive")
    end

    it "keeps the deleted client ids" do
      expect(game.game_protocol_tombstones.pluck(:client_id, :action_id)).to eq([ %w[c1 a1] ])
    end
  end

  context "when the response was lost and the delete is retried" do
    before do
      request!(headers)
      seat_two.update!(status: "banned")
      request!(headers)
    end

    it "answers 204" do
      expect(response).to have_http_status(:no_content)
    end

    it "reverts nothing again" do
      expect(seat_two.reload.status).to eq("banned")
    end
  end

  context "when no event has the action" do
    let(:action_id) { "missing" }
    let(:query) { { rules_version: version + 1 } }
    let(:game) { create(:game, result: "draw") }

    before { request!(headers) }

    it "answers 204 whatever the game state and the version" do
      expect(response).to have_http_status(:no_content)
    end
  end

  context "when the game is finished" do
    let(:game) { create(:game, result: "peace_victory") }

    before { request!(headers) }

    it "answers 409 game_finished with the result" do
      expect([ response.status, json ]).to eq([ 409, error_body("game_finished", "The game is finished", { "result" => "peace_victory" }) ])
    end

    it "keeps the events" do
      expect(journal.count).to eq(2)
    end
  end

  context "with another rules version" do
    let(:query) { { rules_version: version - 1 } }

    before { request!(headers) }

    it "answers 409 rules_version_mismatch with both versions" do
      expect([ response.status, json ])
        .to eq([ 409, error_body("rules_version_mismatch", "The rules version of the client does not match the server", { "server" => version, "client" => version - 1 }) ])
    end

    it "keeps the events" do
      expect(journal.count).to eq(2)
    end
  end

  context "without a rules version" do
    let(:query) { {} }
    let(:action_id) { "missing" }

    before { request!(headers) }

    it "answers 422 rules_version_required, even with nothing to delete" do
      expect([ response.status, json ]).to eq([ 422, error_body("rules_version_required", "rules_version is required") ])
    end
  end

  context "with an action later events depend on" do
    let(:action_id) { "a0" }

    before do
      kept.update!(kind: "foul", target_seats: [ 2 ])
      request!(headers)
    end

    it "answers 422 action_not_removable, depended on" do
      expect([ response.status, json ])
        .to eq([ 422, error_body("action_not_removable", "action cannot be deleted", { "action_id" => "a0", "reason" => "depended_on" }) ])
    end

    it "keeps the events" do
      expect(journal.count).to eq(2)
    end
  end

  context "with a middle action nothing depends on" do
    let(:action_id) { "a0" }

    before { request!(headers) }

    it "deletes it" do
      expect([ response.status, journal.pluck(:client_id) ]).to eq([ 204, [ "c1" ] ])
    end
  end

  context "with the finish of a game reopened in the form" do
    before do
      create(:game_protocol_event, game:, client_id: "c2", action_id: "a1", position: 3, kind: "game_finished", metadata: { "result" => "draw" })
      request!(headers)
    end

    it "answers 422 action_not_removable, game finished" do
      expect([ response.status, json ])
        .to eq([ 422, error_body("action_not_removable", "game_finished cannot be reverted", { "action_id" => "a1", "reason" => "game_finished" }) ])
    end

    it "keeps every event and outcome" do
      expect([ journal.count, seat_two.reload.status, game.game_protocol_tombstones.count ]).to eq([ 3, "voted_out", 0 ])
    end
  end

  context "when the shared delete refuses an event outside validation" do
    before do
      allow(SyncProtocolEventService).to receive(:revert).and_raise(ActiveRecord::RecordNotFound, "Couldn't find GameParticipation")
      request!(headers)
    end

    it "answers 422 event_invalid with a base refusal" do
      expect([ response.status, json ])
        .to eq([ 422, error_body("event_invalid", "Couldn't find GameParticipation", { "client_id" => "c1", "errors" => { "base" => [ "rejected" ] } }) ])
    end
  end

  context "with an action id that holds a dot" do
    let(:action_id) { "a1.b2" }
    let!(:dotted) { create(:game_protocol_event, game:, client_id: "c2", action_id: "a1.b2", position: 3) }

    before { request!(headers) }

    it "deletes that action only" do
      expect([ response.status, journal.to_a ]).to eq([ 204, [ kept, left ] ])
    end
  end

  context "with an unknown slug" do
    let(:slug) { "no-such-game" }

    before { request!(headers) }

    it "answers 404 with the not_found error" do
      expect([ response.status, json ]).to eq([ 404, error_body("not_found", "Not found") ])
    end
  end
  context "when another writer leads" do
    before do
      create(:game_writer, game:, user: judge, web_id: "w1", claimed_at: Time.utc(2026, 12, 2, 17, 58, 40))
      request!(headers)
    end

    it "answers 409 writer_conflict with the writer" do
      expect([ response.status, json.dig("error", "code"), json.dig("error", "details", "writer", "kind") ]).to eq([ 409, "writer_conflict", "web" ])
    end

    it "deletes nothing" do
      expect(journal.count).to eq(2)
    end
  end

  context "when another writer leads and the action is gone" do
    let(:action_id) { "missing" }

    before do
      create(:game_writer, game:, user: judge, web_id: "w1")
      request!(headers)
    end

    it "answers 204: nothing changes" do
      expect(response.status).to eq(204)
    end
  end

  context "when the game never had a writer" do
    before { request!(headers) }

    it "claims the game for the token" do
      expect(game.reload.game_writer.api_token).to eq(api_token)
    end
  end
end
