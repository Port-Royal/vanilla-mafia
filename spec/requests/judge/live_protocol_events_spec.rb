require "rails_helper"

RSpec.describe "Judge live protocol" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:user) { create(:user) }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:game) { create(:game) }
  let!(:seat_two) { create(:game_participation, game:, seat: 2, role_code: nil) }
  let(:current_user) { judge }
  let(:event) { { client_id: "c1", action_id: "a1", kind: "note", phase: "day", day_number: 1, text: "hello" } }
  let(:writer_id) { "web-writer-1" }
  let(:post_events) { ->(*events) { post live_events_judge_protocol_path(game), params: { events:, writer_id: }, as: :json } }
  let(:journal) { game.game_protocol_events.order(:position) }

  before { sign_in current_user }

  describe "GET /judge/protocols/:id/live" do
    let!(:saved) { create(:game_protocol_event, game:, client_id: "saved") }

    before { get live_judge_protocol_path(game) }

    it "returns success" do
      expect(response).to have_http_status(:ok)
    end

    it "hands over the players" do
      node = css_select("#live-protocol").first
      expect(JSON.parse(node["data-live-protocol-players-value"]))
        .to eq([ { "seat" => 2, "name" => seat_two.player.name, "role_code" => nil, "status" => "alive" } ])
    end

    it "hands over the events" do
      node = css_select("#live-protocol").first
      expect(JSON.parse(node["data-live-protocol-events-value"]).map { |row| row["client_id"] }).to eq([ "saved" ])
    end

    context "with the finish from before the result was reset" do
      let!(:old_finish) { create(:game_protocol_event, game:, position: 2, kind: "game_finished", metadata: { "result" => "draw" }) }

      it "leaves the finish out" do
        node = css_select("#live-protocol").first
        expect(JSON.parse(node["data-live-protocol-events-value"]).pluck("client_id")).to eq([ "saved" ])
      end
    end

    it "renders without the site top bar" do
      expect(css_select("#site-top-bar")).to be_empty
    end

    it "renders without the site footer" do
      expect(css_select("#site-footer")).to be_empty
    end

    it "links back to the protocols list" do
      expect(css_select("#live-protocol-bar a[href='#{judge_protocols_path}']")).to be_present
    end

    context "with the overlay link" do
      let(:copier) { css_select("#live-protocol-bar [data-controller='clipboard']").first }
      let(:open_link) { css_select("#live-protocol-bar a[href='#{overlay_game_url(game)}']").first }

      it "hands the table overlay URL to the copy button" do
        expect(copier["data-clipboard-text-value"]).to eq(overlay_url)
      end

      it "confirms the copy with a translated word" do
        expect(copier["data-clipboard-copied-value"]).to eq(I18n.t("live_protocols.overlay_link.copied"))
      end

      it "labels the copy button" do
        expect(copier.at_css("button[type='button'][data-action='click->clipboard#copy'][data-clipboard-target='button']").text.strip)
          .to eq(I18n.t("live_protocols.overlay_link.copy"))
      end

      it "opens the overlay of this game alone in a new tab" do
        expect(open_link.attributes.slice("target", "rel").transform_values(&:value)).to eq("target" => "_blank", "rel" => "noopener")
      end

      it "labels the link to this game's overlay" do
        expect(open_link.text.strip).to eq(I18n.t("live_protocols.overlay_link.game_only"))
      end
    end

    it "hands over where to read the journal and to take over" do
      node = css_select("#live-protocol").first
      expect([ node["data-live-protocol-journal-url-value"], node["data-live-protocol-writer-url-value"] ])
        .to eq([ live_journal_judge_protocol_path(game), live_writer_judge_protocol_path(game) ])
    end

    it "hands over no writer for a game nobody leads" do
      expect(css_select("#live-protocol").first["data-live-protocol-writer-value"]).to eq("null")
    end

    it "hands over the clock of the user's time format" do
      expect(css_select("#live-protocol").first["data-live-protocol-hour12-value"]).to eq("false")
    end

    it "does not flag a game of today" do
      expect(css_select("#live-protocol-bar .unfinished-flag")).to be_empty
    end

    it "shows no toast without a flash message" do
      expect(css_select(".focus-toast")).to be_empty
    end
  end

  describe "GET /judge/protocols/:id/live: the player summary texts" do
    let(:texts) { JSON.parse(css_select("#live-protocol").first["data-live-protocol-texts-value"]) }

    before { get live_judge_protocol_path(game) }

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      it "hands them over" do
        expect(texts["summary"]).to eq(I18n.t("live_protocols.screen.summary").deep_stringify_keys)
      end

      it "keeps the rest of the screen texts" do
        expect(texts["finish"]["done"]).to eq(I18n.t("live_protocols.screen.finish.done"))
      end
    end

    context "when the game is in progress" do
      it "leaves them out" do
        expect(texts).not_to have_key("summary")
      end

      it "keeps the rest of the screen texts" do
        expect(texts["finish"]["done"]).to eq(I18n.t("live_protocols.screen.finish.done"))
      end
    end
  end

  describe "GET /judge/protocols/:id/live: whether the game is finished" do
    let(:finished_value) { css_select("#live-protocol").first["data-live-protocol-finished-value"] }

    before { get live_judge_protocol_path(game) }

    context "when the game is in progress" do
      it "says it is not" do
        expect(finished_value).to eq("false")
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      it "says so" do
        expect(finished_value).to eq("true")
      end
    end
  end

  describe "GET /judge/protocols/:id/live: how many times the game was finished" do
    before do
      %w[draw in_progress].each { |result| game.update!(result:) }
      get live_judge_protocol_path(game)
    end

    it "hands the number over" do
      expect(css_select("#live-protocol").first["data-live-protocol-finishes-count-value"]).to eq("1")
    end
  end

  describe "GET /judge/protocols/:id/live with a writer" do
    let(:writer_value) { JSON.parse(css_select("#live-protocol").first["data-live-protocol-writer-value"]) }

    before do
      create(:game_writer, game:, user: judge, web_id: "w1", claimed_at: Time.utc(2026, 12, 2, 17, 58, 40))
      get live_judge_protocol_path(game)
    end

    context "when the game is in progress" do
      it "hands over the writer for the page to know whether it leads" do
        expect(writer_value).to eq("kind" => "web", "user" => judge.email, "claimed_at" => "2026-12-02T17:58:40.000Z", "web_id" => "w1", "user_id" => judge.id)
      end

      it "hands over the signed-in user for the page to know itself" do
        expect(css_select("#live-protocol").first["data-live-protocol-user-id-value"]).to eq(judge.id.to_s)
      end
    end

    context "when the game is finished" do
      let(:game) { create(:game, result: "draw") }

      it "hands over no writer: the claim no longer gates anything" do
        expect(writer_value).to be_nil
      end
    end
  end

  describe "GET /judge/protocols/:id/live for a user with the 12-hour clock" do
    before do
      judge.update!(datetime_format: "us_12h")
      get live_judge_protocol_path(game)
    end

    it "hands over the 12-hour clock" do
      expect(css_select("#live-protocol").first["data-live-protocol-hour12-value"]).to eq("true")
    end
  end

  describe "GET /judge/protocols/:id/live for a game left unfinished from a past day" do
    let(:game) { create(:game, played_on: Date.current - 1) }

    before { get live_judge_protocol_path(game) }

    it "flags it in the header" do
      expect(css_select("#live-protocol-bar .unfinished-flag").text.strip).to eq(I18n.t("game_protocols.unfinished_game.flag"))
    end
  end

  describe "GET /judge/protocols/:id/live after a protocol is created" do
    let(:competition) { create(:competition, :series) }

    before do
      post judge_protocols_path, params: { game: { game_number: 1, result: "in_progress", competition_id: competition.id }, participations: { "1" => { player_name: "Живой игрок", role_code: "" } } }
      follow_redirect!
    end

    it "opens the live protocol" do
      expect(css_select("#live-protocol")).to be_present
    end

    it "shows the flash message as a toast" do
      expect(css_select(".focus-toast").text).to include(I18n.t("game_protocols.create.success"))
    end
  end

  describe "GET /judge/protocols/:id/live with seats and events out of order" do
    let(:players) { JSON.parse(css_select("#live-protocol").first["data-live-protocol-players-value"]) }
    let(:events) { JSON.parse(css_select("#live-protocol").first["data-live-protocol-events-value"]) }

    before do
      create(:role, code: "don")
      create(:game_participation, game:, seat: 1, role_code: "don")
      create(:game_participation, game:, seat: nil, role_code: "don")
      create(:game_protocol_event, game:, client_id: "later", position: 2)
      create(:game_protocol_event, game:, client_id: "earlier", position: 1)
      get live_judge_protocol_path(game)
    end

    it "lists only seated players, by seat" do
      expect(players.pluck("seat")).to eq([ 1, 2 ])
    end

    it "hands the judge the roles" do
      expect(players.first["role_code"]).to eq("don")
    end

    it "lists events by position" do
      expect(events.pluck("client_id")).to eq(%w[earlier later])
    end
  end

  describe "an unknown game" do
    before { get live_judge_protocol_path("no-such-game") }

    it "answers 404" do
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /judge/protocols/:id/live/events" do
    context "when the result was reset since the page last read the game" do
      let(:finish) { event.merge(kind: "game_finished", metadata: { result: "draw" }) }

      before do
        %w[peace_victory in_progress].each { |result| game.update!(result:) }
        post live_events_judge_protocol_path(game), params: { events: [ finish ], finishes_count:, writer_id: }, as: :json
      end

      context "with a finish from before" do
        let(:finishes_count) { 0 }

        it "answers 409 with the number of finishes, as for a finished game" do
          expect([ response.status, response.parsed_body, game.reload.result ]).to eq([ 409, { "finishes_count" => 1 }, "in_progress" ])
        end
      end

      context "with a finish made since" do
        let(:finishes_count) { 1 }

        it "finishes the game" do
          expect([ response.status, game.reload.result ]).to eq([ 200, "draw" ])
        end
      end

      context "with a finish of a page that does not send the number" do
        let(:finishes_count) { nil }

        it "finishes the game" do
          expect([ response.status, game.reload.result ]).to eq([ 200, "draw" ])
        end
      end
    end

    context "when a retry was waiting for the lock" do
      let(:left) { event.merge(kind: "player_left", target_seats: [ 2 ], metadata: { reason: "killed" }) }

      before do
        allow_any_instance_of(Game).to receive(:with_lock).and_wrap_original do |original, &block|
          create(:game_protocol_event, game:, client_id: "c1", position: 1)
          original.call(&block)
        end
        post_events.call(left)
      end

      it "answers saved" do
        expect(response.parsed_body).to eq("saved" => [ "c1" ])
      end

      it "does not apply the outcome again" do
        expect(seat_two.reload.status).to eq("alive")
      end
    end

    context "when the game finished while the request waited for the lock" do
      before do
        allow_any_instance_of(Game).to receive(:with_lock).and_wrap_original do |original, &block|
          Game.where(id: game.id).update_all(result: "draw", finishes_count: 5)
          original.call(&block)
        end
        post_events.call(event)
      end

      it "answers 409 with the number of finishes as it was under the lock" do
        expect([ response.status, response.parsed_body ]).to eq([ 409, { "finishes_count" => 5 } ])
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "with new events" do
      before do
        post_events.call(event, event.merge(client_id: "c2", kind: "foul", actor_seat: 2, target_seats: [ 2 ], metadata: { x: [ 1 ] }))
      end

      it "answers with what is saved" do
        expect(response.parsed_body).to eq("saved" => %w[c1 c2])
      end

      it "keeps the order they were sent in" do
        expect(journal.map { |row| [ row.client_id, row.position ] }).to eq([ [ "c1", 1 ], [ "c2", 2 ] ])
      end

      it "stores every field" do
        expect(journal.last).to have_attributes(
          action_id: "a1", kind: "foul", phase: "day", day_number: 1, actor_seat: 2,
          target_seats: [ 2 ], text: "hello", metadata: { "x" => [ 1 ] }
        )
      end

      it "continues the positions on the next request" do
        post_events.call(event.merge(client_id: "c3"))

        expect(journal.last.position).to eq(3)
      end
    end

    context "when the same client_id is sent again" do
      before do
        2.times { post_events.call(event) }
      end

      it "creates one record" do
        expect(journal.count).to eq(1)
      end

      it "still answers saved" do
        expect(response.parsed_body).to eq("saved" => [ "c1" ])
      end
    end

    context "when a client_id repeats inside one request" do
      before { post_events.call(event, event.merge(text: "retried")) }

      it "creates one record" do
        expect(journal.map(&:text)).to eq([ "hello" ])
      end

      it "names it once" do
        expect(response.parsed_body).to eq("saved" => [ "c1" ])
      end
    end

    context "when the same client_id exists in another game" do
      before do
        create(:game_protocol_event, client_id: "c1")
        post_events.call(event)
      end

      it "saves the event" do
        expect(journal.count).to eq(1)
      end
    end

    context "when an event has an outcome" do
      before { post_events.call(event.merge(kind: "player_left", target_seats: [ 2 ], metadata: { reason: "killed" })) }

      it "applies it" do
        expect(seat_two.reload.status).to eq("killed_by_mafia")
      end
    end

    context "when a retried event has an outcome" do
      let(:left) { event.merge(kind: "player_left", target_seats: [ 2 ], metadata: { reason: "killed" }) }

      before do
        post_events.call(left)
        seat_two.reload.update!(status: "alive")
        post_events.call(left)
      end

      it "does not apply it twice" do
        expect(seat_two.reload.status).to eq("alive")
      end
    end

    context "when one event of the batch is invalid" do
      before { post_events.call(event, event.merge(client_id: "c2", kind: "bogus")) }

      it "answers 422" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "reports the errors" do
        expect(response.parsed_body["errors"]).to be_present
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when an outcome names an empty seat" do
      before { post_events.call(event, event.merge(client_id: "c2", kind: "player_left", target_seats: [ 7 ], metadata: { reason: "killed" })) }

      it "answers 422" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when roles name an unknown role" do
      before { post_events.call(event.merge(kind: "roles", phase: "deal", metadata: { roles: { "2" => "nobody" } })) }

      it "answers 422" do
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "when no events are sent" do
      before { post live_events_judge_protocol_path(game), params: { writer_id: }, as: :json }

      it "saves nothing and answers an empty list" do
        expect(response.parsed_body).to eq("saved" => [])
      end
    end

    context "when events are sent as an object" do
      before { post live_events_judge_protocol_path(game), params: { events: event, writer_id: }, as: :json }

      it "answers 422 with the refusal" do
        expect([ response.status, response.parsed_body ]).to eq([ 422, { "errors" => [ "events must be an array" ] } ])
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when events are sent as text" do
      before { post live_events_judge_protocol_path(game), params: { events: "c1", writer_id: }, as: :json }

      it "answers 422 with the refusal" do
        expect([ response.status, response.parsed_body ]).to eq([ 422, { "errors" => [ "events must be an array" ] } ])
      end
    end

    context "when events hold an element that is not an object" do
      before { post_events.call("c1") }

      it "answers 422 with the refusal" do
        expect([ response.status, response.parsed_body ]).to eq([ 422, { "errors" => [ "events must be an array of objects" ] } ])
      end
    end

    context "when events hold a valid event and a number" do
      before { post_events.call(event, 42) }

      it "answers 422 with the refusal" do
        expect([ response.status, response.parsed_body ]).to eq([ 422, { "errors" => [ "events must be an array of objects" ] } ])
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when more than 500 events are sent" do
      before { post_events.call(*Array.new(501) { |index| event.merge(client_id: "c#{index}") }) }

      it "answers 422 with the refusal" do
        expect([ response.status, response.parsed_body ]).to eq([ 422, { "errors" => [ "A batch holds at most 500 events" ] } ])
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when exactly 500 events are sent" do
      before { post_events.call(*Array.new(500) { |index| event.merge(client_id: "c#{index}") }) }

      it "saves them" do
        expect([ response.status, journal.count ]).to eq([ 200, 500 ])
      end
    end

    context "when events are sent as null" do
      before { post live_events_judge_protocol_path(game), params: { events: nil, writer_id: }, as: :json }

      it "saves nothing and answers an empty list" do
        expect([ response.status, response.parsed_body ]).to eq([ 200, { "saved" => [] } ])
      end
    end

    context "when the game is not in progress" do
      let(:game) { create(:game, result: "draw") }

      before { post_events.call(event) }

      it "answers 409" do
        expect(response).to have_http_status(:conflict)
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when the response to the finishing request was lost" do
      let(:finish) { event.merge(kind: "game_finished", metadata: { result: "draw" }) }

      before { 2.times { post_events.call(finish) } }

      it "answers saved to the retry" do
        expect(response.parsed_body).to eq("saved" => [ "c1" ])
      end
    end
  end

  describe "nominee broadcasts" do
    let(:sent) { [] }
    let(:nomination) { event.merge(kind: "nominate", actor_seat: 1, target_seats: [ 2 ]) }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) { |_game, payload| sent << payload unless payload[:scope] == "phase" }
    end

    it "sends the list after a nomination" do
      post_events.call(nomination)

      expect(sent).to eq([ { scope: "nominees", seats: [ 2 ] } ])
    end

    it "addresses the list to this game" do
      post_events.call(nomination)

      expect(GameProtocolChannel).to have_received(:broadcast_to).with(game, { scope: "nominees", seats: [ 2 ] })
    end

    it "sends nothing when the list stays the same" do
      post_events.call(event)

      expect(sent).to be_empty
    end

    it "sends the list after its deletion" do
      post_events.call(nomination)
      delete live_event_judge_protocol_path(game, "a1"), params: { writer_id: }, as: :json

      expect(sent.last).to eq(scope: "nominees", seats: [])
    end

    it "sends nothing for a retried request" do
      post_events.call(nomination)
      post_events.call(nomination)

      expect(sent.size).to eq(1)
    end

    it "sends nothing for a rejected batch" do
      post_events.call(nomination, event.merge(client_id: "c2", kind: "bogus"))

      expect(sent).to be_empty
    end
  end

  describe "foul broadcasts" do
    let(:sent) { [] }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] unless payload[:scope] == "phase" }
      post_events.call(event.merge(kind: "foul", target_seats: [ 2 ]))
    end

    it "sends every seat's counters after a foul" do
      expect(sent).to eq([ [ game, { scope: "fouls", fouls: { 2 => { fouls: 1, tech: 0 } } } ] ])
    end

    it "sends them again after an undo" do
      delete live_event_judge_protocol_path(game, "a1"), params: { writer_id: }, as: :json

      expect(sent.last).to eq([ game, { scope: "fouls", fouls: {} } ])
    end
  end

  describe "shot broadcasts" do
    let(:sent) { [] }
    let(:shot) { event.merge(kind: "shot", phase: "night", day_number: 0, target_seats: [ 2 ]) }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] unless payload[:scope] == "phase" }
    end

    it "sends the shots after a shot" do
      post_events.call(shot)

      expect(sent).to eq([ [ game, { scope: "shots", shots: [ { night: 1, target_seat: 2 } ] } ] ])
    end

    context "when roles are hidden" do
      let(:game) { create(:game, hide_roles: true) }

      it "still sends them" do
        post_events.call(shot)

        expect(sent.map(&:last)).to eq([ { scope: "shots", shots: [ { night: 1, target_seat: 2 } ] } ])
      end
    end
  end

  describe "check broadcasts" do
    let(:sent) { [] }
    let(:check) { event.merge(kind: "don_check", phase: "night", day_number: 0, actor_seat: 1, target_seats: [ 2 ], metadata: { result: "not_sheriff" }) }
    let(:public_check) { { scope: "checks", checks: [ { night: 1, kind: "don", target_seat: 2, result: "not_sheriff" } ] } }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] unless payload[:scope] == "phase" }
    end

    context "when roles are public" do
      it "sends the checks after a check" do
        post_events.call(check)

        expect(sent).to eq([ [ game, public_check ] ])
      end

      it "sends the list without it after an undo" do
        post_events.call(check)
        delete live_event_judge_protocol_path(game, "a1"), params: { writer_id: }, as: :json

        expect(sent.last).to eq([ game, { scope: "checks", checks: [] } ])
      end
    end

    context "when roles are hidden" do
      let(:game) { create(:game, hide_roles: true) }

      it "sends nothing" do
        post_events.call(check)

        expect(sent).to be_empty
      end
    end
  end

  describe "phase broadcasts" do
    let(:sent) { [] }
    let(:phases) { sent.select { |_target, payload| payload[:scope] == "phase" } }
    let(:to_vote) { event.merge(client_id: "c2", action_id: "a2", kind: "speaker", text: nil) }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
      post_events.call(event)
    end

    it "sends the phase when the journal starts" do
      expect(phases).to eq([ [ game, { scope: "phase", phase: "day" } ] ])
    end

    it "sends the new phase when it changes" do
      post_events.call(to_vote)

      expect(phases.last).to eq([ game, { scope: "phase", phase: "voting" } ])
    end

    it "sends nothing when the phase stays the same" do
      post_events.call(event.merge(client_id: "c2"))

      expect(phases.size).to eq(1)
    end

    it "sends the phase back after an undo" do
      post_events.call(to_vote)
      delete live_event_judge_protocol_path(game, "a2"), params: { writer_id: }, as: :json

      expect(phases.last).to eq([ game, { scope: "phase", phase: "day" } ])
    end
  end

  describe "moves by another player on the speech" do
    let(:sent) { [] }
    let(:claim) { event.merge(kind: "claim", actor_seat: 2, text: nil, metadata: { role: "sheriff", speech_seat: 6 }) }
    let(:shown) { event.merge(client_id: "c2", kind: "shown_check", actor_seat: 2, text: nil, target_seats: [ 5 ], metadata: { result: "black", speech_seat: 6 }) }

    before do
      allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] unless payload[:scope] == "phase" }
      post_events.call(claim, shown)
    end

    it "saves the claim and the shown check with the speech they were made on" do
      expect(journal.map { |saved| [ saved.kind, saved.actor_seat, saved.target_seats, saved.metadata ] }).to eq([
        [ "claim", 2, [], { "role" => "sheriff", "speech_seat" => 6 } ],
        [ "shown_check", 2, [ 5 ], { "result" => "black", "speech_seat" => 6 } ]
      ])
    end

    it "sends nothing to the overlay" do
      expect(sent).to be_empty
    end
  end

  describe "DELETE /judge/protocols/:id/live/events/:action_id" do
    let(:delete_action) { ->(action_id) { delete live_event_judge_protocol_path(game, action_id), params: { writer_id: }, as: :json } }

    context "with the last action" do
      let!(:other) { create(:game_protocol_event, game:, action_id: "keep", position: 1) }
      let!(:foreign) { create(:game_protocol_event, action_id: "undo", position: 9) }

      before do
        create(:game_protocol_event, game:, action_id: "undo", position: 2, kind: "foul")
        create(:game_protocol_event, game:, action_id: "undo", position: 3, kind: "tech")
        delete_action.call("undo")
      end

      it "answers no content" do
        expect(response).to have_http_status(:no_content)
      end

      it "removes the whole group of this game only" do
        expect(GameProtocolEvent.where(id: [ other.id, foreign.id ]).count).to eq(2)
        expect(journal.to_a).to eq([ other ])
      end
    end

    context "with roles confirmed from the form" do
      let!(:role_don) { create(:role, code: "don") }
      let(:roles) { event.merge(kind: "roles", phase: "deal", metadata: { roles: { "2" => "don" }, previous_roles: { "2" => "don" } }) }

      before { seat_two.update!(role_code: "don") }

      it "keeps the form's role through confirm and undo" do
        post_events.call(roles)
        delete_action.call("a1")

        expect(seat_two.reload.role_code).to eq("don")
      end
    end

    context "with a group that has outcomes" do
      let(:left) { event.merge(kind: "player_left", target_seats: [ 2 ], metadata: { reason: "voted" }) }

      it "brings the status back through the whole cycle" do
        post_events.call(left)
        statuses = [ seat_two.reload.status ]
        delete_action.call("a1")

        expect(statuses << seat_two.reload.status).to eq(%w[voted_out alive])
      end

      it "reverts newest first" do
        post_events.call(
          event.merge(kind: "player_left", target_seats: [ 2 ], metadata: { reason: "removed" }),
          event.merge(client_id: "c2", kind: "player_restored", target_seats: [ 2 ])
        )
        delete_action.call("a1")

        expect(seat_two.reload.status).to eq("alive")
      end
    end

    context "when a repeated delete was waiting for the lock" do
      before do
        create(:game_protocol_event, game:, action_id: "a1", kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => "voted" })
        allow_any_instance_of(Game).to receive(:with_lock).and_wrap_original do |original, &block|
          GameProtocolEvent.where(action_id: "a1").delete_all
          seat_two.update!(status: "banned")
          original.call(&block)
        end
        delete_action.call("a1")
      end

      it "answers no content" do
        expect(response).to have_http_status(:no_content)
      end

      it "does not revert again" do
        expect(seat_two.reload.status).to eq("banned")
      end
    end

    context "when rows of a group were written out of position order" do
      before do
        seat_two.update!(status: "alive")
        create(:game_protocol_event, game:, action_id: "a1", position: 2, kind: "player_restored", target_seats: [ 2 ])
        create(:game_protocol_event, game:, action_id: "a1", position: 1, kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => "removed" })
        delete_action.call("a1")
      end

      it "still reverts by position, newest first" do
        expect(seat_two.reload.status).to eq("alive")
      end
    end

    context "when a revert fails halfway through a group" do
      before do
        seat_two.update!(status: "voted_out")
        create(:game_protocol_event, game:, action_id: "a1", position: 1, kind: "player_restored", target_seats: [ 2 ])
        create(:game_protocol_event, game:, action_id: "a1", position: 2, kind: "player_left", target_seats: [ 2 ], metadata: { "reason" => "voted" })
        allow(SyncProtocolEventService).to receive(:revert).and_call_original
        allow(SyncProtocolEventService).to receive(:revert).with(having_attributes(position: 1), any_args).and_raise(ActiveRecord::RecordNotFound)
        delete_action.call("a1")
      end

      it "rolls the status back" do
        expect(seat_two.reload.status).to eq("voted_out")
      end

      it "keeps every event" do
        expect(journal.count).to eq(2)
      end
    end

    context "with an action id that holds a dot" do
      let!(:plain) { create(:game_protocol_event, game:, action_id: "a1", position: 1) }

      before do
        create(:game_protocol_event, game:, action_id: "a1.b2", position: 2)
        delete_action.call("a1.b2")
      end

      it "deletes that action only" do
        expect([ response.status, journal.to_a ]).to eq([ 204, [ plain ] ])
      end
    end

    # Built by hand: the route helper refuses an id with a slash, as it checks the constraint on the raw value, and
    # only the page (with encodeURIComponent) ever builds this URL.
    context "with an action id that holds a slash, URL-encoded the way the page sends it" do
      let!(:plain) { create(:game_protocol_event, game:, action_id: "a1", position: 1) }

      before do
        create(:game_protocol_event, game:, action_id: "a1/b2", position: 2)
        delete "#{live_events_judge_protocol_path(game)}/a1%2Fb2", params: { writer_id: }, as: :json
      end

      it "deletes that action only" do
        expect([ response.status, journal.to_a ]).to eq([ 204, [ plain ] ])
      end
    end

    context "with a middle action that may not be deleted" do
      before do
        create(:game_protocol_event, game:, action_id: "mid", position: 1, kind: "foul")
        create(:game_protocol_event, game:, action_id: "end", position: 2)
        delete_action.call("mid")
      end

      it "explains the refusal" do
        expect(response.parsed_body["errors"]).to eq([ "action cannot be deleted" ])
      end

      it "answers 422" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "keeps the events" do
        expect(journal.count).to eq(2)
      end
    end

    context "with a middle action that may be deleted" do
      before do
        create(:game_protocol_event, game:, action_id: "mid", position: 1, kind: "note")
        create(:game_protocol_event, game:, action_id: "end", position: 2)
        delete_action.call("mid")
      end

      it "removes it and keeps the others" do
        expect(journal.map(&:action_id)).to eq([ "end" ])
      end
    end

    context "when a late duplicate of the request that wrote an undone action arrives" do
      let(:left) { event.merge(kind: "player_left", target_seats: [ 2 ], metadata: { reason: "voted" }) }

      before do
        post_events.call(left)
        delete_action.call("a1")
        post_events.call(left)
      end

      it "answers saved" do
        expect(response.parsed_body).to eq("saved" => [ "c1" ])
      end

      it "writes nothing back" do
        expect([ journal.count, seat_two.reload.status ]).to eq([ 0, "alive" ])
      end
    end

    context "when the action is already gone" do
      before { delete_action.call("missing") }

      it "answers no content for a retry" do
        expect(response).to have_http_status(:no_content)
      end
    end

    context "when the game is not in progress" do
      let(:game) { create(:game, result: "draw") }

      before do
        create(:game_protocol_event, game:, action_id: "a1")
        delete_action.call("a1")
      end

      it "answers 409 with the number of finishes" do
        expect([ response.status, response.parsed_body ]).to eq([ 409, { "finishes_count" => 0 } ])
      end

      it "keeps the event" do
        expect(journal.count).to eq(1)
      end
    end

    context "when a reopened game asks to undo its finish" do
      before do
        create(:game_protocol_event, game:, action_id: "a1", kind: "game_finished", metadata: { "result" => "draw" })
        delete_action.call("a1")
      end

      it "answers 204" do
        expect(response).to have_http_status(:no_content)
      end

      it "deletes the event" do
        expect(journal.count).to eq(0)
      end
    end
  end

  [
    [ "without access", -> { sign_in user } ],
    [ "with the flag off", -> { toggle.update!(enabled: false) } ]
  ].each do |name, setup|
    context "when #{name}" do
      before { instance_exec(&setup) }

      it "hides the page" do
        get live_judge_protocol_path(game)

        expect(response).to have_http_status(:not_found)
      end

      it "refuses to create" do
        post_events.call(event)

        expect([ response.status, journal.count ]).to eq([ 404, 0 ])
      end

      it "refuses to delete" do
        create(:game_protocol_event, game:, action_id: "a1")
        delete live_event_judge_protocol_path(game, "a1"), params: { writer_id: }, as: :json

        expect([ response.status, journal.count ]).to eq([ 404, 1 ])
      end
    end
  end
  describe "one writer per game" do
    let_it_be(:token) { create(:api_token, user: judge, name: "Pixel 8 стол 1") }

    let(:judges) { [] }

    before { allow(LiveProtocolChannel).to receive(:broadcast_to) { |_target, payload| judges << payload } }

    context "when the game never had a writer" do
      before { post_events.call(event) }

      it "claims the game for this browser as the signed-in user" do
        expect(game.reload.game_writer.slice(:user_id, :web_id, :api_token_id).symbolize_keys).to eq(user_id: judge.id, web_id: "web-writer-1", api_token_id: nil)
      end

      it "tells the judges who leads and that the journal changed" do
        expect(judges.map { |payload| payload[:scope] }).to eq(%w[writer journal])
      end
    end

    context "when MafHost leads" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token: token, claimed_at: Time.utc(2026, 12, 2, 18, 20))
        post_events.call(event)
      end

      it "answers 409 with the writer for the page" do
        expect([ response.status, response.parsed_body ])
          .to eq([ 409, { "writer" => { "kind" => "api_token", "device" => "Pixel 8 стол 1", "user" => judge.email, "claimed_at" => "2026-12-02T18:20:00.000Z" } } ])
      end

      it "saves nothing" do
        expect(journal.count).to eq(0)
      end
    end

    context "when another browser leads" do
      before do
        create(:game_writer, game:, user: judge, web_id: "web-writer-2")
        create(:game_protocol_event, game:, action_id: "a1")
        delete live_event_judge_protocol_path(game, "a1"), params: { writer_id: }, as: :json
      end

      it "refuses a delete with the writer" do
        expect([ response.status, response.parsed_body.dig("writer", "web_id") ]).to eq([ 409, "web-writer-2" ])
      end

      it "keeps the action" do
        expect(journal.count).to eq(1)
      end
    end

    context "when another judge sends the web id of the browser that leads" do
      before do
        create(:game_writer, game:, user: create(:user, :judge), web_id: writer_id)
        post_events.call(event)
      end

      it "answers 409 with the writer and saves nothing" do
        expect([ response.status, response.parsed_body.dig("writer", "web_id"), journal.count ]).to eq([ 409, writer_id, 0 ])
      end
    end

    context "when a write comes without a writer id" do
      let(:writer_id) { "" }

      before { post_events.call(event) }

      it "answers 422 and saves nothing" do
        expect([ response.status, journal.count, game.reload.game_writer ]).to eq([ 422, 0, nil ])
      end
    end

    context "when a delete comes without a writer id" do
      before do
        create(:game_protocol_event, game:, action_id: "a1")
        delete live_event_judge_protocol_path(game, "a1"), as: :json
      end

      it "answers 422 and deletes nothing" do
        expect([ response.status, journal.count ]).to eq([ 422, 1 ])
      end
    end

    context "when the writer id is too long" do
      let(:writer_id) { "x" * 65 }

      before { post_events.call(event) }

      it "answers 422 and saves nothing" do
        expect([ response.status, journal.count ]).to eq([ 422, 0 ])
      end
    end

    context "when a write without a writer id meets another writer" do
      let(:writer_id) { "" }

      before do
        create(:game_writer, :api, game:)
        post_events.call(event)
      end

      it "refuses the request before asking who leads" do
        expect(response).to have_http_status(:unprocessable_content)
      end
    end

    context "when a write with a 64-character writer id meets another writer" do
      let(:writer_id) { "x" * 64 }

      before do
        create(:game_writer, :api, game:)
        post_events.call(event)
      end

      it "asks who leads" do
        expect(response).to have_http_status(:conflict)
      end
    end
  end
end
