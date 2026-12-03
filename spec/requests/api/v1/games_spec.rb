require "rails_helper"

RSpec.describe "API v1: games" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }
  let_it_be(:competition) { create(:competition, :series, name: "Зимний кубок 2026") }
  let_it_be(:today) { Date.current }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }

  describe "GET /api/v1/games" do
    let_it_be(:other_competition) { create(:competition, :series) }
    let_it_be(:first_table) do
      create(:game, competition:, played_on: today, table_number: 1, game_number: 3, games_total: 10, judge: "Mr. Wolf")
    end
    let_it_be(:no_table) { create(:game, competition:, played_on: today, table_number: nil, game_number: 4, result: "peace_victory") }
    let_it_be(:second_table) { create(:game, competition: other_competition, played_on: today, table_number: 2, game_number: 2) }
    let_it_be(:left_unfinished) { create(:game, competition:, played_on: today - 1, table_number: 1, game_number: 7) }
    let_it_be(:finished_yesterday) { create(:game, competition:, played_on: today - 1, table_number: 1, game_number: 8, result: "draw") }
    let_it_be(:undated) { create(:game, competition: other_competition, played_on: nil, table_number: 3, game_number: 1) }
    let_it_be(:journal) { create(:game_protocol_event, game: first_table) }
    let_it_be(:finished_journal) { create(:game_protocol_event, game: no_table) }

    let(:params) { {} }
    let(:slugs) { json["games"].pluck("slug") }

    def request!(request_headers)
      get api_v1_games_path, params:, headers: request_headers
    end

    it_behaves_like "an API v1 endpoint behind a token"

    context "without a filter" do
      before { request!(headers) }

      it "answers 200" do
        expect(response).to have_http_status(:ok)
      end

      it "forbids caching" do
        expect(response.headers["Cache-Control"]).to eq("private, no-store")
      end

      it "lists today's games and every game in progress by day, table and number, undated last" do
        expect(slugs).to eq([ left_unfinished, first_table, no_table, second_table, undated ].map(&:slug))
      end

      it "describes a game without roles" do
        expect(json["games"].second).to eq(
          "slug" => first_table.slug,
          "competition" => { "slug" => competition.slug, "name" => "Зимний кубок 2026" },
          "played_on" => today.iso8601,
          "table" => 1,
          "game_number" => 3,
          "games_total" => 10,
          "judge" => "Mr. Wolf",
          "result" => "in_progress",
          "journal_started" => true,
          "writer" => nil
        )
      end

      it "reports a game without a journal as not started" do
        expect(json["games"].fourth).to include("slug" => second_table.slug, "journal_started" => false)
      end

      it "reports a game without a table number at table 1" do
        expect(json["games"].third).to include("slug" => no_table.slug, "table" => 1, "result" => "peace_victory")
      end

      it "reports an undated game without a date" do
        expect(json["games"].last).to include("slug" => undated.slug, "played_on" => nil, "games_total" => nil, "judge" => nil)
      end
    end

    context "with filter=today" do
      let(:params) { { filter: "today" } }

      before { request!(headers) }

      it "lists the games played today, finished ones included" do
        expect(slugs).to eq([ first_table, no_table, second_table ].map(&:slug))
      end
    end

    context "with filter=in_progress" do
      let(:params) { { filter: "in_progress" } }

      before { request!(headers) }

      it "lists every game in progress, from past days and undated too" do
        expect(slugs).to eq([ left_unfinished, first_table, second_table, undated ].map(&:slug))
      end
    end

    context "with an empty filter" do
      let(:params) { { filter: "" } }

      before { request!(headers) }

      it "lists both, as without a filter" do
        expect(slugs).to eq([ left_unfinished, first_table, no_table, second_table, undated ].map(&:slug))
      end
    end

    context "with table=1" do
      let(:params) { { table: "1" } }

      before { request!(headers) }

      it "lists table 1 with the games saved without a table number" do
        expect(slugs).to eq([ left_unfinished, first_table, no_table ].map(&:slug))
      end
    end

    context "with table=2 and filter=in_progress" do
      let(:params) { { table: "2", filter: "in_progress" } }

      before { request!(headers) }

      it "combines both" do
        expect(slugs).to eq([ second_table.slug ])
      end
    end

    context "with a table number with a leading zero" do
      let_it_be(:eighth_table) { create(:game, competition:, played_on: today, table_number: 8, game_number: 1) }
      let(:params) { { table: "08" } }

      before { request!(headers) }

      it "reads it as a decimal number" do
        expect(slugs).to eq([ eighth_table.slug ])
      end
    end

    context "with an empty table" do
      let(:params) { { table: "" } }

      before { request!(headers) }

      it "lists every table" do
        expect(slugs).to eq([ left_unfinished, first_table, no_table, second_table, undated ].map(&:slug))
      end
    end

    context "with a table at which nothing runs" do
      let(:params) { { table: "9" } }

      before { request!(headers) }

      it "returns an empty list" do
        expect(json).to eq("games" => [])
      end
    end

    shared_examples "an invalid parameter" do |parameter|
      it "answers 422 with the invalid_parameter error" do
        expect([ response.status, json ]).to eq([ 422, { "error" => { "code" => "invalid_parameter", "message" => "Invalid #{parameter}", "details" => { "parameter" => parameter } } } ])
      end
    end

    context "with an unknown filter" do
      let(:params) { { filter: "finished" } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "filter"
    end

    context "with a table that is not a number" do
      let(:params) { { table: "1a" } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "table"
    end

    context "with a table number with an underscore" do
      let(:params) { { table: "1_0" } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "table"
    end

    context "with a table that starts with a letter" do
      let(:params) { { table: "a1" } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "table"
    end

    context "with a table given as a list" do
      let(:params) { { table: [ "1" ] } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "table"
    end

    context "with table 0" do
      let(:params) { { table: "0" } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "table"
    end

    context "with a table and a filter both invalid" do
      let(:params) { { table: "x", filter: "x" } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "filter"
    end

    context "with writers" do
      let_it_be(:anna) { create(:user, :judge, player: create(:player, name: "Анна")) }

      before do
        create(:game_writer, game: first_table, user: anna, web_id: "w1", claimed_at: Time.utc(2026, 12, 2, 18, 1, 9, 120_000))
        create(:game_writer, :api, :released, game: second_table, user: judge, api_token:, claimed_at: Time.utc(2026, 12, 2, 17, 0),
                                              released_at: Time.utc(2026, 12, 2, 17, 30))
        request!(headers)
      end

      it "shows who leads each game" do
        expect(json["games"].second["writer"]).to eq("kind" => "web", "user" => "Анна", "claimed_at" => "2026-12-02T18:01:09.120Z", "you" => false)
      end

      it "shows a released claim of the token as its own" do
        expect(json["games"].fourth["writer"]).to include("kind" => "api_token", "device" => api_token.name, "you" => true,
                                                          "released_at" => "2026-12-02T17:30:00.000Z")
      end
    end

    context "when counting queries with writers" do
      let(:queries) { queries_during { request!(headers) } }

      before do
        [ first_table, second_table, undated ].each do |game|
          user = create(:user, :judge, player: create(:player))
          create(:game_writer, :api, game:, user:, api_token: create(:api_token, user:))
        end
      end

      it "loads the writers, their tokens, users and players in one query each" do
        expect([ /FROM "game_writers"/, /FROM "api_tokens" WHERE "api_tokens"."id" IN/, /FROM "users" WHERE "users"."id" IN/, /FROM "players"/ ]
          .map { |pattern| queries.grep(pattern).size }).to eq([ 1, 1, 1, 1 ])
      end
    end

    context "when counting queries" do
      let(:queries) { queries_during { request!(headers) } }

      it "loads the competitions in one query" do
        expect(queries.grep(/FROM "competitions"/).size).to eq(1)
      end

      it "finds the started journals of the listed games only, in one query" do
        expect(queries.grep(/FROM "game_protocol_events"/)).to contain_exactly(/WHERE "game_protocol_events"."game_id" IN/)
      end
    end
  end

  describe "GET /api/v1/games/:slug" do
    let_it_be(:peace) { create(:role, code: "peace", name: "Мирный") }
    let_it_be(:don) { create(:role, code: "don", name: "Дон") }
    let_it_be(:game) do
      create(:game, competition:, played_on: today, table_number: 1, game_number: 3, games_total: 10, judge: "Mr. Wolf", hide_roles: true)
    end
    let_it_be(:ivan) { create(:player, name: "Иван") }
    let_it_be(:mila) { create(:player, name: "Мила") }
    let_it_be(:oleg) { create(:player, name: "Олег") }
    let_it_be(:mila_seat) { create(:game_participation, game:, player: mila, seat: 2, role: don) }
    let_it_be(:oleg_seat) { create(:game_participation, game:, player: oleg, seat: 3, role: nil, status: "banned") }
    let_it_be(:ivan_seat) { create(:game_participation, game:, player: ivan, seat: 1, role: peace) }
    let_it_be(:unseated) { create(:game_participation, game:, seat: nil, role: peace) }

    let(:slug) { game.slug }

    def request!(request_headers)
      get api_v1_game_path(slug), headers: request_headers
    end

    it_behaves_like "an API v1 endpoint behind a token"

    context "with a game whose journal has not started" do
      before { request!(headers) }

      it "answers 200" do
        expect(response).to have_http_status(:ok)
      end

      it "forbids caching" do
        expect(response.headers["Cache-Control"]).to eq("private, no-store")
      end

      it "returns the game with its seats and roles, whatever hide_roles says" do
        expect(json).to eq(
          "slug" => game.slug,
          "competition" => { "slug" => competition.slug, "name" => "Зимний кубок 2026" },
          "played_on" => today.iso8601,
          "table" => 1,
          "game_number" => 3,
          "games_total" => 10,
          "judge" => "Mr. Wolf",
          "result" => "in_progress",
          "hide_roles" => true,
          "rules_version" => GameProtocolEvent::RULES_VERSION,
          "seats" => [
            { "seat" => 1, "player" => { "slug" => ivan.slug, "name" => "Иван" }, "role_code" => "peace", "status" => "alive" },
            { "seat" => 2, "player" => { "slug" => mila.slug, "name" => "Мила" }, "role_code" => "don", "status" => "alive" },
            { "seat" => 3, "player" => { "slug" => oleg.slug, "name" => "Олег" }, "role_code" => nil, "status" => "banned" }
          ],
          "journal_started" => false,
          "writer" => nil,
          "host_state" => nil
        )
      end
    end

    context "with a writer" do
      before do
        create(:game_writer, :api, game:, user: judge, api_token:, claimed_at: Time.utc(2026, 12, 2, 18, 0, 2, 4000))
        request!(headers)
      end

      it "shows the writer" do
        expect(json["writer"]).to eq("kind" => "api_token", "device" => api_token.name, "user" => judge.email, "claimed_at" => "2026-12-02T18:00:02.004Z", "you" => true)
      end
    end

    context "with a started journal" do
      let_it_be(:event) { create(:game_protocol_event, game:) }

      before { request!(headers) }

      it "reports the journal as started" do
        expect(json["journal_started"]).to be(true)
      end
    end

    context "with a game without seated players" do
      let_it_be(:unseated_game) { create(:game, competition:) }
      let_it_be(:unseated_only) { create(:game_participation, game: unseated_game, seat: nil, role: don) }
      let(:slug) { unseated_game.slug }

      before { request!(headers) }

      it "returns no seats and no role of the unseated player" do
        expect([ json["seats"], response.body.include?("role_code") ]).to eq([ [], false ])
      end
    end

    context "with an unknown slug" do
      let(:slug) { "no-such-game" }

      before { request!(headers) }

      it "answers 404 with the not_found error" do
        expect([ response.status, json ]).to eq([ 404, { "error" => { "code" => "not_found", "message" => "Not found", "details" => {} } } ])
      end
    end

    context "when counting queries" do
      let(:queries) { queries_during { request!(headers) } }

      it "loads the players in one query" do
        expect(queries.grep(/FROM "players"/).size).to eq(1)
      end
    end
  end
end
