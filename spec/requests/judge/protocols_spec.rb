require "rails_helper"

RSpec.describe "Judge::Protocols" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:role) { create(:role, code: "don", name: "Дон") }
  let_it_be(:player) { create(:player, name: "Тестовый") }
  let_it_be(:competition) { create(:competition, :series) }

  def valid_participations_params
    params = {}
    params["1"] = { player_name: "Тестовый", role_code: "don", plus: "1", minus: "0", best_move: "", notes: "", status: "alive" }
    (2..10).each { |i| params[i.to_s] = { player_name: "", role_code: "", plus: "", minus: "", best_move: "", notes: "", status: "alive" } }
    params
  end

  describe "GET /judge/protocols" do
    context "when user is admin" do
      before { sign_in admin }

      it "returns success" do
        get judge_protocols_path
        expect(response).to have_http_status(:ok)
      end

      context "with in-progress and finished games" do
        let!(:in_progress) { create(:game, game_number: 77, result: "in_progress", competition:) }
        let!(:finished) { create(:game, game_number: 78, result: "peace_victory", competition:) }
        let(:in_progress_links) { response.parsed_body.css("#in-progress-protocols tbody a").pluck("href") }
        let(:finished_links) { response.parsed_body.css("#finished-protocols tbody a").pluck("href") }

        before { get judge_protocols_path }

        it "lists the in-progress game in its own section" do
          expect(in_progress_links).to eq([ edit_judge_protocol_path(in_progress) ])
        end

        it "lists the finished game in its own section" do
          expect(finished_links).to eq([ edit_judge_protocol_path(finished) ])
        end

        it "shows the result of the finished game" do
          expect(response.parsed_body.at_css("#finished-protocols .vm-pill").text.strip)
            .to eq(I18n.t("activerecord.attributes.game.results.peace_victory"))
        end

        it "shows no empty-state message" do
          expect(response.parsed_body.css(".empty-protocols")).to be_empty
        end
      end

      context "with writers of the games" do
        let!(:led_by_mafhost) { create(:game, game_number: 77, competition:) }
        let!(:led_in_browser) { create(:game, game_number: 78, competition:) }
        let!(:released) { create(:game, game_number: 79, competition:) }
        let!(:free) { create(:game, game_number: 80, competition:) }
        let!(:finished) { create(:game, game_number: 81, result: "draw", competition:) }
        let(:notes) { response.parsed_body.css(".writer-note").map { |node| node.text.strip } }

        before do
          create(:game_writer, :api, game: led_by_mafhost, user: admin)
          create(:game_writer, game: led_in_browser, user: create(:user, player: create(:player, name: "Анна")))
          create(:game_writer, :released, game: released, user: admin)
          create(:game_writer, game: finished, user: admin)
          get judge_protocols_path
        end

        it "notes who leads each in-progress game, and nothing for the free ones" do
          expect(notes).to eq([ I18n.t("game_protocols.index.led_by_mafhost"), I18n.t("game_protocols.index.led_by", user: "Анна") ])
        end

        it "puts the note under the game in its row" do
          expect(response.parsed_body.css("#in-progress-protocols tbody tr").map { |row| row.css(".writer-note").size }).to eq([ 1, 1, 0, 0 ])
        end
      end

      context "when counting queries with writers" do
        let(:sql) { queries_during { get judge_protocols_path } }

        before do
          3.times do |number|
            game = create(:game, game_number: 90 + number, competition:)
            create(:game_writer, game:, user: create(:user, player: create(:player)))
          end
        end

        it "loads the writers, their users and players in one query each" do
          expect([ /FROM "game_writers"/, /FROM "users" WHERE "users"."id" IN/, /FROM "players" WHERE "players"."id" IN/ ]
            .map { |pattern| sql.grep(pattern).size }).to eq([ 1, 1, 1 ])
        end
      end

      context "with in-progress games saved out of date order" do
        let!(:later) { create(:game, game_number: 1, played_on: Date.current, competition:) }
        let!(:earlier) { create(:game, game_number: 2, played_on: Date.current - 1, competition:) }
        let(:in_progress_links) { response.parsed_body.css("#in-progress-protocols tbody a").pluck("href") }

        before { get judge_protocols_path }

        it "lists them oldest first" do
          expect(in_progress_links).to eq([ earlier, later ].map { edit_judge_protocol_path(it) })
        end
      end

      context "with finished games from different days" do
        let!(:older) { create(:game, game_number: 1, played_on: Date.current - 2, result: "draw", competition:) }
        let!(:newer) { create(:game, game_number: 1, played_on: Date.current - 1, result: "mafia_victory", competition:) }
        let!(:newer_later_number) { create(:game, game_number: 2, played_on: Date.current - 1, result: "draw", competition:) }
        let!(:newer_other_table) do
          create(:game, game_number: 2, played_on: Date.current - 1, table_number: 2, result: "draw", competition:)
        end
        let!(:dateless) { create(:game, game_number: 3, played_on: nil, result: "draw", competition:) }
        let(:finished_links) { response.parsed_body.css("#finished-protocols tbody a").pluck("href") }

        before { get judge_protocols_path }

        it "lists them newest first, the later-created game first on a tie, a dateless game last" do
          expected = [ newer_other_table, newer_later_number, newer, older, dateless ]
          expect(finished_links).to eq(expected.map { edit_judge_protocol_path(it) })
        end
      end

      context "with more finished games than fit on a page" do
        let_it_be(:page_size) { Pagy::OPTIONS[:limit] }
        let_it_be(:oldest) { create(:game, game_number: 1, played_on: Date.current - 30, result: "draw", competition:) }
        let_it_be(:newer_games) do
          (2..page_size + 1).map { create(:game, game_number: it, played_on: Date.current - 1, result: "draw", competition:) }
        end
        let(:finished_links) { response.parsed_body.css("#finished-protocols tbody a").pluck("href") }
        let(:pager_links) { response.parsed_body.css("#finished-protocols nav a").pluck("href") }

        it "leaves the oldest one off the first page" do
          get judge_protocols_path
          expect(finished_links).not_to include(edit_judge_protocol_path(oldest))
        end

        it "shows a full page of games on the first page" do
          get judge_protocols_path
          expect(finished_links.size).to eq(page_size)
        end

        it "shows the oldest one on the second page" do
          get judge_protocols_path(page: 2)
          expect(finished_links).to eq([ edit_judge_protocol_path(oldest) ])
        end

        context "when the requested page is past the last one" do
          before { get judge_protocols_path(page: 9) }

          it "does not say there are no finished protocols" do
            expect(response.parsed_body.css("#finished-protocols .empty-protocols")).to be_empty
          end

          it "shows the pager to get back to the existing pages" do
            expect(pager_links).to include(judge_protocols_path(page: 2))
          end
        end
      end

      context "with games from several competitions" do
        let(:sql) { queries_during { get judge_protocols_path } }

        before do
          create_list(:game, 2, played_on: Date.current)
          create_list(:game, 2, played_on: Date.current, result: "draw")
        end

        it "loads the competitions of both lists in bulk" do
          expect(sql.grep(/FROM "competitions" WHERE "competitions"."id" = /)).to be_empty
        end

        it "does not ask whether each list is empty in a separate query" do
          expect(sql.grep(/SELECT 1 AS one FROM "games"/)).to be_empty
        end
      end

      context "without any games" do
        before { get judge_protocols_path }

        it "says there are no in-progress protocols" do
          expect(response.parsed_body.at_css("#in-progress-protocols .empty-protocols").text.strip)
            .to eq(I18n.t("game_protocols.index.no_in_progress"))
        end

        it "says there are no finished protocols" do
          expect(response.parsed_body.at_css("#finished-protocols .empty-protocols").text.strip)
            .to eq(I18n.t("game_protocols.index.no_finished"))
        end
      end

      it "shows edit link for each in-progress game" do
        game = create(:game, game_number: 80, result: "in_progress", competition: competition)
        get judge_protocols_path
        expect(response.body).to include(edit_judge_protocol_path(game))
      end

      context "with games in progress from today and from a past day" do
        let!(:stale) { create(:game, game_number: 81, played_on: Date.current - 1, competition:) }
        let!(:today) { create(:game, game_number: 82, played_on: Date.current, competition:) }
        let(:flagged) { response.parsed_body.css("tr:has(.unfinished-flag) a").pluck("href") }

        before { get judge_protocols_path }

        it "flags only the game from a past day" do
          expect(flagged).to eq([ edit_judge_protocol_path(stale) ])
        end

        it "explains the flag" do
          expect(response.parsed_body.at_css(".unfinished-flag").text.strip).to eq(I18n.t("game_protocols.unfinished_game.flag"))
        end
      end
    end

    context "when user is regular user" do
      let(:user) { create(:user) }

      before { sign_in user }

      it "returns not found" do
        get judge_protocols_path
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is not signed in" do
      it "redirects to sign in" do
        get judge_protocols_path
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "GET /judge/protocols/next_game_number" do
    let_it_be(:day) { Date.new(2026, 11, 3) }
    let_it_be(:last_game) { create(:game, competition:, played_on: day, table_number: 2, game_number: 4) }

    let(:query) { { competition_id: competition.id, played_on: day.iso8601, table_number: "2" } }
    let(:body) { response.parsed_body }

    context "when user is a judge" do
      before do
        sign_in judge
        get next_game_number_judge_protocols_path, params: query
      end

      context "when the table already has games that day" do
        it "returns the last number, the next one and the hint" do
          expect(body).to eq("last" => 4, "next" => 5, "hint" => I18n.t("game_protocols.next_game_number.hint", number: 4))
        end
      end

      context "when the table has no games that day" do
        let(:query) { super().merge(table_number: "3") }

        it "starts from 1 without a hint" do
          expect(body).to eq("last" => nil, "next" => 1, "hint" => nil)
        end
      end

      context "when the table is blank" do
        let(:query) { super().merge(table_number: "") }

        it "looks at table 1, where blank-table games belong" do
          expect(body).to eq("last" => nil, "next" => 1, "hint" => nil)
        end
      end

      context "when the table is not a number" do
        let(:query) { super().merge(table_number: "abc") }

        it "falls back to table 1" do
          expect(body["next"]).to eq(1)
        end
      end

      context "when the date is blank" do
        let(:query) { super().merge(played_on: "") }

        it "suggests nothing" do
          expect(body).to eq("last" => nil, "next" => nil, "hint" => nil)
        end
      end

      context "when the date is not a date" do
        let(:query) { super().merge(played_on: "soon") }

        it "suggests nothing" do
          expect(body).to eq("last" => nil, "next" => nil, "hint" => nil)
        end
      end

      context "when the competition is blank" do
        let(:query) { super().merge(competition_id: "") }

        it "suggests nothing" do
          expect(body).to eq("last" => nil, "next" => nil, "hint" => nil)
        end
      end
    end

    context "when table 1 holds games" do
      let_it_be(:blank_table_game) { create(:game, competition:, played_on: day, table_number: nil, game_number: 6) }
      let_it_be(:first_table_game) { create(:game, competition:, played_on: day, table_number: 1, game_number: 8) }

      before do
        sign_in judge
        get next_game_number_judge_protocols_path, params: query
      end

      context "when the table is blank" do
        let(:query) { super().merge(table_number: "") }

        it "counts games with and without a table number" do
          expect(body.values_at("last", "next")).to eq([ 8, 9 ])
        end
      end

      context "when the table is not sent" do
        let(:query) { super().except(:table_number) }

        it "looks at table 1" do
          expect(body.values_at("last", "next")).to eq([ 8, 9 ])
        end
      end
    end

    context "when a required value is not sent" do
      before { sign_in judge }

      %i[competition_id played_on].each do |key|
        it "suggests nothing without #{key}" do
          get next_game_number_judge_protocols_path, params: query.except(key)

          expect(body).to eq("last" => nil, "next" => nil, "hint" => nil)
        end
      end
    end

    context "when user cannot manage protocols" do
      before do
        sign_in create(:user)
        get next_game_number_judge_protocols_path, params: query
      end

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is not signed in" do
      before { get next_game_number_judge_protocols_path, params: query }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "GET /judge/protocols/new" do
    context "when user is admin" do
      before do
        sign_in admin
        get new_judge_protocol_path
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "shows no overlay link for an unsaved game" do
        expect(response.parsed_body.css("[data-controller='clipboard']")).to be_empty
      end

      it "renders every display setting unchecked in the overlay row" do
        labels = response.parsed_body.css("input[type='checkbox'][name^='game[hide_']").map { |box| [ box.parent.text.strip, box.key?("checked") ] }
        expect(labels).to eq([ [ "Скрыть роли", false ], [ "Скрыть номер игры", false ], [ "Скрыть номер стола", false ], [ "Скрыть фазу и таймер", false ] ])
      end

      it "wires the next game number lookup" do
        expect(response.parsed_body.at_css("[data-controller='next-game-number']")["data-next-game-number-url-value"])
          .to eq(next_game_number_judge_protocols_path)
      end

      it "renders an empty hint next to the game number" do
        expect(response.parsed_body.at_css("#game_number_hint[data-next-game-number-target='hint'][hidden]").text).to be_empty
      end

      it "renders the new protocol form" do
        expect(response.body).to include(I18n.t("game_protocols.new.title"))
      end

      it "pre-fills judge with current user's player nickname" do
        claimed_player = create(:player, name: "AdminNick")
        admin.update!(player: claimed_player)
        get new_judge_protocol_path
        expect(response.body).to include('id="game_judge" value="AdminNick"')
      end

      it "leaves judge blank when user has no claimed player" do
        expect(response.body).to include('id="game_judge" value=""')
      end

      it "has no best move seats column" do
        assert_select "th", text: GameParticipation.human_attribute_name(:best_move_seats), count: 0
      end

      it "has no best move seats input" do
        assert_select "[name^='participations[1][best_move_seats]']", count: 0
      end

      it "only accepts an unsigned minus" do
        assert_select "input[name='participations[1][minus]'][min='0']"
      end

      it "does not show the win column or checkbox" do
        expect(response.body).not_to include('name="participations[1][win]"')
      end

      it "renders result section with same layout as other form rows" do
        expect(response.body).not_to include("<fieldset")
        expect(response.body).not_to include("<legend")
      end

      context "with a running season that has a series" do
        let_it_be(:season) { create(:competition, :season, name: "Season Parent", position: 2) }
        let_it_be(:series) { create(:competition, :series, parent: season, name: "Season Series") }
        let_it_be(:earlier_tournament) { create(:competition, :tournament, position: 1) }
        let(:competition_options) { response.parsed_body.css("select[name='game[competition_id]'] option:not([value=''])").pluck("value") }
        let(:stages) { JSON.parse(response.parsed_body.at_css("[data-cascade-select-options-value]")["data-cascade-select-options-value"]) }

        before { get new_judge_protocol_path }

        it "offers the season in the competition dropdown" do
          assert_select "select[name='game[competition_id]'] option[value='#{season.id}']", text: "Season Parent"
        end

        it "still offers the other running competitions" do
          assert_select "select[name='game[competition_id]'] option[value='#{competition.id}']"
        end

        it "orders the competition dropdown by position" do
          expect(competition_options & [ season.id.to_s, earlier_tournament.id.to_s ]).to eq([ earlier_tournament.id.to_s, season.id.to_s ])
        end

        it "lists the series among the season's stages" do
          expect(stages[season.id.to_s]).to eq([ [ "Season Series", series.id ] ])
        end
      end

      it "excludes child competitions from the competition dropdown" do
        create(:competition, :series, parent: competition, name: "Child Series")
        get new_judge_protocol_path
        assert_select "select[name='game[competition_id]'] option", text: "Child Series", count: 0
      end

      it "excludes finished competitions from the dropdown" do
        finished_comp = create(:competition, :series, name: "Finished Series", ended_on: 1.day.ago)
        get new_judge_protocol_path
        expect(response.body).not_to include("Finished Series")
      end

      context "with players who last played on different days" do
        let_it_be(:late_player) { create(:player, name: "Яков") }
        let_it_be(:early_player) { create(:player, name: "Анна") }
        let(:player_options) { response.body.scan(/data-player-name="([^"]+)"/).flatten }

        before_all do
          create(:game_participation, player: late_player, game: create(:game, competition:, played_on: Date.new(2026, 12, 1)))
          create(:game_participation, player: early_player, game: create(:game, competition:, played_on: Date.new(2026, 3, 1)))
        end

        before { get new_judge_protocol_path }

        it "offers the most recent players first and those who never played last" do
          expect(player_options).to eq(%w[Яков Анна Тестовый])
        end

        it "offers every player" do
          expect(player_options).to include("Яков", "Анна", "Тестовый")
        end
      end

      it "renders the stage selector" do
        assert_select "select[name='game[stage_id]']"
      end

      it "includes child competitions in the stage selector data" do
        create(:competition, :series, parent: competition, name: "Серия 5")
        get new_judge_protocol_path
        expect(response.body).to include("Серия 5")
      end

      it "renders a new stage name input" do
        assert_select "input[name='game[new_stage_name]']"
      end

      it "keeps the new stage name out of autosave" do
        assert_select "input[name='game[new_stage_name]'][data-protocol-autosave-skip]"
      end
    end

    context "when user is judge" do
      before do
        sign_in judge
        get new_judge_protocol_path
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "renders the new protocol form" do
        expect(response.body).to include(I18n.t("game_protocols.new.title"))
      end
    end

    context "when user is regular user" do
      let(:user) { create(:user) }

      before do
        sign_in user
        get new_judge_protocol_path
      end

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is not signed in" do
      before { get new_judge_protocol_path }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "POST /judge/protocols" do
    context "when the live protocol toggle is on" do
      before do
        create(:feature_toggle, key: "live_protocol", enabled: true)
        sign_in admin
      end

      it "opens a new game in progress in the live protocol" do
        post judge_protocols_path, params: { game: { game_number: 77, played_on: "2026-01-15", result: "in_progress", competition_id: competition.id }, participations: { "1" => { player_name: "Живой игрок", role_code: "" } } }

        expect(response).to redirect_to(live_judge_protocol_path(Game.last))
      end

      it "returns to the protocol list after a game entered as finished" do
        post judge_protocols_path, params: { game: { game_number: 78, played_on: "2026-01-15", result: "draw", competition_id: competition.id }, participations: { "1" => { player_name: "Живой игрок", role_code: "" } } }

        expect(response).to redirect_to(judge_protocols_path)
      end
    end

    context "when user is admin" do
      before { sign_in admin }

      context "with a game left unfinished from a past day" do
        let!(:stale) { create(:game, table_number: stale_table, played_on: Date.current - 2, result: "in_progress") }
        let(:stale_table) { nil }
        let(:table_number) { "" }
        let(:game_params) { { game_number: 1, played_on: Date.current.iso8601, table_number:, result: "in_progress", competition_id: competition.id } }
        let(:create_protocol) { -> { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } } }

        context "when the new protocol is at the same table" do
          it "does not create the game" do
            expect { create_protocol.call }.not_to change(Game, :count)
          end

          it "explains why" do
            create_protocol.call
            expect([ response.status, response.parsed_body.at_css("#unfinished-game").text.squish ])
              .to eq([ 422, I18n.t("game_protocols.unfinished_game.message", table: 1, date: I18n.l(stale.played_on, format: :long), game: stale.in_season_name) + " " + I18n.t("game_protocols.unfinished_game.link") ])
          end

          it "links to the unfinished game" do
            create_protocol.call
            expect(response.parsed_body.at_css("#unfinished-game a")["href"]).to eq(edit_judge_protocol_path(stale))
          end

          it "keeps the entered players" do
            create_protocol.call
            expect(response.body).to include("Тестовый")
          end

          context "with a judge and a new stage entered" do
            let(:game_params) { { game_number: 1, played_on: Date.current.iso8601, table_number:, judge: "Судья Вечера", result: "in_progress", competition_id: competition.id, new_stage_name: "Финал", stage_id: "" } }

            it "keeps the entered judge" do
              create_protocol.call
              expect(response.parsed_body.at_css("input[name='game[judge]']")["value"]).to eq("Судья Вечера")
            end

            it "creates no stage" do
              expect { create_protocol.call }.not_to change(Competition, :count)
            end
          end
        end

        context "when the table is given explicitly as 1" do
          let(:table_number) { "1" }

          it "does not create the game" do
            expect { create_protocol.call }.not_to change(Game, :count)
          end
        end

        context "when the new protocol is at another table" do
          let(:table_number) { "2" }

          it "creates the game" do
            expect { create_protocol.call }.to change(Game, :count).by(1)
          end
        end

        context "when the unfinished game is at another table" do
          let(:stale_table) { 3 }

          it "creates the game" do
            expect { create_protocol.call }.to change(Game, :count).by(1)
          end
        end
      end

      context "with a game still in progress today at the same table" do
        let!(:running) { create(:game, table_number: 1, played_on: Date.current, result: "in_progress") }
        let(:game_params) { { game_number: 2, played_on: Date.current.iso8601, table_number: "1", result: "in_progress", competition_id: competition.id } }

        it "creates the game" do
          expect {
            post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          }.to change(Game, :count).by(1)
        end
      end

      context "with valid params" do
        let(:game_params) { { game_number: 99, played_on: "2026-01-15", judge: "Иван", result: "peace_victory", competition_id: competition.id } }

        it "creates a game and returns to the protocol list" do
          expect {
            post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          }.to change(Game, :count).by(1)

          expect(response).to redirect_to(judge_protocols_path)
        end

        it "creates participations for filled seats" do
          expect {
            post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          }.to change(GameParticipation, :count).by(1)
        end
      end

      context "when the protocol list opens after creating a finished game" do
        let(:game_params) { { game_number: 99, played_on: "2026-01-15", result: "peace_victory", competition_id: competition.id } }

        before do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          follow_redirect!
        end

        it "shows the success notice" do
          expect(response.parsed_body.text).to include(I18n.t("game_protocols.create.success"))
        end

        it "offers a new protocol" do
          assert_select "a[href='#{new_judge_protocol_path}']", text: I18n.t("game_protocols.index.new_protocol")
        end

        it "lists the created game as finished" do
          assert_select "#finished-protocols a[href='#{edit_judge_protocol_path(Game.last)}']"
        end
      end

      context "with existing stage" do
        let_it_be(:stage) { create(:competition, :series, parent: competition, name: "Серия 3") }
        let(:game_params) { { game_number: 96, result: "peace_victory", competition_id: competition.id, stage_id: stage.id } }

        it "sets the game competition to the selected stage" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.competition).to eq(stage)
        end
      end

      context "with new stage name" do
        let(:game_params) { { game_number: 94, result: "peace_victory", competition_id: competition.id, new_stage_name: "Серия 7" } }

        it "creates a new child competition" do
          expect {
            post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          }.to change(Competition, :count).by(1)
        end

        it "sets the game competition to the new stage" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.competition.name).to eq("Серия 7")
          expect(Game.last.competition.parent).to eq(competition)
        end

        it "gives the new stage its parent's kind" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.competition).to be_series
        end
      end

      context "with new stage name under a season" do
        let_it_be(:season) { create(:competition, :season) }
        let(:game_params) { { game_number: 93, result: "peace_victory", competition_id: season.id, new_stage_name: "Серия 2" } }

        it "creates the new stage as a series" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.competition).to have_attributes(parent: season, kind: "series")
        end
      end

      context "with new stage name already used under another parent" do
        let_it_be(:season) { create(:competition, :season, slug: "sezon-7") }
        let_it_be(:other_series) { create(:competition, :series, parent: create(:competition, :season), name: "Серия 1") }
        let(:game_params) { { game_number: 92, result: "peace_victory", competition_id: season.id, new_stage_name: "Серия 1" } }

        before { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } }

        it "saves the protocol under the new stage" do
          expect(Game.last.competition).to have_attributes(parent: season, name: "Серия 1")
        end

        it "prefixes the new stage's slug with the season's" do
          expect(Game.last.competition.slug).to eq("sezon-7-seriya-1")
        end
      end

      context "with new stage name already used under the same parent" do
        let_it_be(:existing_stage) { create(:competition, :series, parent: competition, name: "Серия 4") }
        let(:game_params) { { game_number: 91, judge: "Судья Вечера", result: "peace_victory", competition_id: competition.id, stage_id: "", new_stage_name: "Серия 4" } }
        let(:create_protocol) { -> { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } } }

        it "creates no stage" do
          expect { create_protocol.call }.not_to change(Competition, :count)
        end

        it "creates no game" do
          expect { create_protocol.call }.not_to change(Game, :count)
        end

        it "renders the form again" do
          create_protocol.call
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "shows that the stage name is taken" do
          create_protocol.call
          expect(response.parsed_body.at_css("[role='alert']").text).to include(I18n.t("game_protocols.stage_name_taken"))
        end

        it "keeps the entered judge" do
          create_protocol.call
          expect(response.parsed_body.at_css("input[name='game[judge]']")["value"]).to eq("Судья Вечера")
        end

        it "keeps the entered stage name" do
          create_protocol.call
          expect(response.parsed_body.at_css("input[name='game[new_stage_name]']")["value"]).to eq("Серия 4")
        end
      end

      context "with a new stage whose slug is already used by an unrelated competition" do
        let_it_be(:season) { create(:competition, :season, slug: "sezon-8") }
        let_it_be(:unrelated) { create(:competition, :tournament, slug: "sezon-8-seriya-3") }
        let(:game_params) { { game_number: 84, result: "peace_victory", competition_id: season.id, stage_id: "", new_stage_name: "Серия 3" } }

        before { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } }

        it "shows the validation error of the stage" do
          expect(response.parsed_body.at_css("[role='alert']").text).to include("Slug уже существует")
        end
      end

      context "when another judge saves the same new stage first" do
        let(:children) { instance_double(ActiveRecord::Associations::CollectionProxy) }
        let(:game_params) { { game_number: 85, judge: "Судья Вечера", result: "peace_victory", competition_id: competition.id, stage_id: "", new_stage_name: "Серия 6" } }
        let(:create_protocol) { -> { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } } }

        before do
          allow(Competition).to receive(:find).and_call_original
          allow(Competition).to receive(:find).with(competition.id.to_s).and_return(competition)
          allow(competition).to receive(:children).and_return(children)
          allow(children).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)
        end

        it "renders the form again" do
          create_protocol.call
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "shows that the stage name is taken" do
          create_protocol.call
          expect(response.parsed_body.at_css("[role='alert']").text).to include(I18n.t("game_protocols.stage_name_taken"))
        end

        it "keeps the entered stage name" do
          create_protocol.call
          expect(response.parsed_body.at_css("input[name='game[new_stage_name]']")["value"]).to eq("Серия 6")
        end
      end

      context "with a new stage and a protocol that fails to save" do
        let(:game_params) { { game_number: 83, result: "peace_victory", competition_id: competition.id, stage_id: "", new_stage_name: "Серия 8" } }
        let(:participations_params) { valid_participations_params.tap { |params| params["1"][:minus] = "-1" } }
        let(:create_protocol) { -> { post judge_protocols_path, params: { game: game_params, participations: participations_params } } }

        it "creates no stage" do
          expect { create_protocol.call }.not_to change(Competition, :count)
        end

        it "creates no game" do
          expect { create_protocol.call }.not_to change(Game, :count)
        end

        it "renders the form again" do
          create_protocol.call
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "keeps the entered stage name" do
          create_protocol.call
          expect(response.parsed_body.at_css("input[name='game[new_stage_name]']")["value"]).to eq("Серия 8")
        end

        it "keeps the selected competition" do
          create_protocol.call
          expect(response.parsed_body.at_css("select[name='game[competition_id]'] option[selected]")["value"]).to eq(competition.id.to_s)
        end

        it "leaves no stage selected" do
          create_protocol.call
          expect(response.parsed_body.at_css("select[name='game[stage_id]']")["data-selected-value"]).to eq("")
        end

        context "when submitted again with a valid protocol" do
          before { create_protocol.call }

          it "creates the stage" do
            expect {
              post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
            }.to change(Competition, :count).by(1)
          end
        end
      end

      context "with an existing stage and a protocol that fails to save" do
        let_it_be(:stage) { create(:competition, :series, parent: competition, name: "Серия 10") }
        let(:game_params) { { game_number: 82, result: "peace_victory", competition_id: competition.id, stage_id: stage.id, new_stage_name: "" } }
        let(:participations_params) { valid_participations_params.tap { |params| params["1"][:minus] = "-1" } }

        before { post judge_protocols_path, params: { game: game_params, participations: participations_params } }

        it "keeps the selected stage" do
          expect(response.parsed_body.at_css("select[name='game[stage_id]']")["data-selected-value"]).to eq(stage.id.to_s)
        end
      end

      context "with a blank new stage name and an existing stage" do
        let_it_be(:stage) { create(:competition, :series, parent: competition, name: "Серия 5") }
        let(:game_params) { { game_number: 90, result: "peace_victory", competition_id: competition.id, stage_id: stage.id, new_stage_name: "" } }

        it "sets the game competition to the selected stage" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.competition).to eq(stage)
        end
      end

      context "with a blank stage" do
        let(:game_params) { { game_number: 89, result: "peace_victory", competition_id: competition.id, stage_id: "", new_stage_name: "" } }

        it "sets the game competition to the selected competition" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.competition).to eq(competition)
        end
      end

      context "with new stage name and no competition given" do
        let(:game_params) { { game_number: 87, result: "peace_victory", new_stage_name: "Серия 9" } }
        let(:create_protocol) { -> { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } } }

        it "creates no stage" do
          expect { create_protocol.call }.not_to change(Competition, :count)
        end

        it "renders the form again" do
          create_protocol.call
          expect(response).to have_http_status(:unprocessable_content)
        end
      end

      context "with new stage name under a competition that does not exist" do
        let(:game_params) { { game_number: 86, result: "peace_victory", competition_id: 0, new_stage_name: "Серия 9" } }

        it "responds not found" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(response).to have_http_status(:not_found)
        end
      end

      context "with new stage name but no competition" do
        let(:game_params) { { game_number: 88, result: "peace_victory", competition_id: "", new_stage_name: "Серия 9" } }
        let(:create_protocol) { -> { post judge_protocols_path, params: { game: game_params, participations: valid_participations_params } } }

        it "creates no stage" do
          expect { create_protocol.call }.not_to change(Competition, :count)
        end

        it "renders the form again" do
          create_protocol.call
          expect(response).to have_http_status(:unprocessable_content)
        end
      end

      context "with valid result" do
        let(:game_params) { { game_number: 97, result: "peace_victory", competition_id: competition.id } }

        it "persists the chosen result" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last).to be_peace_victory
        end
      end

      context "with table_number" do
        let(:game_params) { { game_number: 88, result: "peace_victory", competition_id: competition.id, table_number: "3" } }

        it "persists the submitted table_number" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.table_number).to eq(3)
        end
      end

      context "with display settings" do
        let(:game_params) do
          { game_number: 84, result: "peace_victory", competition_id: competition.id, hide_roles: "1", hide_game_info: "0", hide_table_info: "1",
            hide_host_state: "1" }
        end

        it "persists them" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.slice(:hide_roles, :hide_game_info, :hide_table_info, :hide_host_state).values).to eq([ true, false, true, true ])
        end
      end

      context "with games_total" do
        let(:game_params) { { game_number: 86, result: "peace_victory", competition_id: competition.id, games_total: "90" } }

        it "persists the submitted games_total" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.games_total).to eq(90)
        end
      end

      context "with blank table_number" do
        let(:game_params) { { game_number: 87, result: "peace_victory", competition_id: competition.id, table_number: "" } }

        it "stores nil table_number" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(Game.last.table_number).to be_nil
        end
      end

      context "with in_progress result" do
        let(:game_params) { { game_number: 95, result: "in_progress", competition_id: competition.id } }

        it "redirects to edit instead of the protocol list" do
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          expect(response).to redirect_to(edit_judge_protocol_path(Game.last))
        end
      end

      context "with a game number already played in the competition" do
        let!(:existing) { create(:game, competition:, game_number: 5, played_on: Date.new(2026, 1, 14), table_number: 1, result: "peace_victory") }
        let(:table_number) { "1" }
        let(:game_params) { { game_number: 5, played_on:, table_number:, result: "peace_victory", competition_id: competition.id } }

        context "when the new game is on another day" do
          let(:played_on) { "2026-01-15" }

          it "creates the game" do
            expect {
              post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
            }.to change(Game, :count).by(1)
          end
        end

        context "when the new game is on the same day at another table" do
          let(:played_on) { existing.played_on.iso8601 }
          let(:table_number) { "2" }

          it "creates the game" do
            expect {
              post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
            }.to change(Game, :count).by(1)
          end
        end

        context "when the new game is on the same day at the same table" do
          let(:played_on) { existing.played_on.iso8601 }

          it "does not create the game" do
            expect {
              post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
            }.not_to change(Game, :count)
          end

          it "explains that the number is taken on that day" do
            post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
            expect(response.body).to include("Номер игры уже есть в этом соревновании за этим столом в этот день")
          end
        end
      end

      context "with invalid result" do
        let(:game_params) { { game_number: 96, result: "invalid", competition_id: competition.id } }

        it "rejects the invalid result" do
          expect {
            post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
          }.not_to change(Game, :count)
          expect(response).to have_http_status(:unprocessable_content)
        end
      end

      context "with invalid game params and invalid status" do
        let(:invalid_game_params) { { game_number: 1 } }

        it "re-renders without raising on unknown status" do
          bad_params = valid_participations_params.deep_dup
          bad_params["1"][:status] = "vaporized"

          expect {
            post judge_protocols_path, params: { game: invalid_game_params, participations: bad_params }
          }.not_to raise_error
          expect(response).to have_http_status(:unprocessable_content)
        end
      end

      context "with invalid game params" do
        let(:invalid_game_params) { { game_number: 1 } }

        it "renders the form with errors" do
          post judge_protocols_path, params: { game: invalid_game_params, participations: valid_participations_params }
          expect(response).to have_http_status(:unprocessable_content)
        end

        it "does not create a game" do
          expect {
            post judge_protocols_path, params: { game: invalid_game_params, participations: valid_participations_params }
          }.not_to change(Game, :count)
        end

        it "preserves submitted player name in the re-rendered form" do
          post judge_protocols_path, params: { game: invalid_game_params, participations: valid_participations_params }
          expect(response.body).to include("Тестовый")
        end

        it "preserves submitted player name for new players" do
          params_with_new_player = valid_participations_params.merge(
            "2" => { player_name: "Совсем Новый", role_code: "don", plus: "1", minus: "0", best_move: "", notes: "" }
          )
          post judge_protocols_path, params: { game: invalid_game_params, participations: params_with_new_player }
          expect(response.body).to include("Совсем Новый")
        end
      end
    end

    context "when user is judge" do
      before { sign_in judge }

      let(:game_params) { { game_number: 98, played_on: "2026-01-15", judge: "Мария", result: "mafia_victory", competition_id: competition.id } }

      it "creates a game and returns to the protocol list" do
        expect {
          post judge_protocols_path, params: { game: game_params, participations: valid_participations_params }
        }.to change(Game, :count).by(1)

        expect(response).to redirect_to(judge_protocols_path)
      end
    end

    context "when user is regular user" do
      let(:user) { create(:user) }

      before { sign_in user }

      it "returns not found" do
        post judge_protocols_path, params: { game: { game_number: 1 }, participations: valid_participations_params }
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is not signed in" do
      it "redirects to sign in" do
        post judge_protocols_path, params: { game: { game_number: 1 }, participations: valid_participations_params }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "PATCH /judge/protocols/:id with a started journal" do
    let(:journal_game) { create(:game) }
    let!(:seated) { create(:game_participation, game: journal_game, player: create(:player, name: "На месте"), seat: 2) }

    before do
      create(:game_protocol_event, game: journal_game)
      sign_in admin
      patch judge_protocol_path(journal_game), params: {
        game: { game_number: journal_game.game_number, competition_id: journal_game.competition_id },
        participations: { "2" => { player_name: "Другой" } }
      }
    end

    it "shows the reason" do
      expect(response.body).to include(I18n.t("game_protocols.seat_locked", seat: 2))
    end

    it "answers as a refused form" do
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  # An admin may remove a role while a judge has the form open.
  describe "PATCH /judge/protocols/:id with a role that does not exist" do
    let(:stale_game) { create(:game) }
    let(:stored_role) { create(:role) }
    let!(:seated) { create(:game_participation, game: stale_game, player: create(:player, name: "На месте"), seat: 2, role: stored_role) }

    before do
      sign_in judge
      patch judge_protocol_path(stale_game), params: {
        game: { game_number: stale_game.game_number, competition_id: stale_game.competition_id },
        participations: { "2" => { player_name: "На месте", role_code: "nope" } }
      }
    end

    it "shows the reason" do
      expect(response.parsed_body.at_css("[role='alert']").text).to include("Роль «nope» не найдена")
    end

    it "answers as a refused form" do
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "keeps the stored role" do
      expect(seated.reload.role_code).to eq(stored_role.code)
    end
  end

  describe "GET /judge/protocols/:id/edit" do
    context "with the live protocol toggle" do
      let(:live_game) { create(:game) }

      before { sign_in admin }

      it "links to the live protocol when it is on" do
        create(:feature_toggle, key: "live_protocol", enabled: true)
        get edit_judge_protocol_path(live_game)

        assert_select "a[href=?]", live_judge_protocol_path(live_game)
      end

      it "hides the link when it is off" do
        get edit_judge_protocol_path(live_game)

        assert_select "a[href=?]", live_judge_protocol_path(live_game), count: 0
      end
    end

    context "with a finished game" do
      let(:finished_game) { create(:game, result: "mafia_victory") }

      before do
        sign_in admin
        get edit_judge_protocol_path(finished_game)
      end

      it "opens the form" do
        expect(response).to have_http_status(:ok)
      end

      it "keeps the game result chosen" do
        assert_select "input[name='game[result]'][value='mafia_victory'][checked]"
      end
    end

    context "with the live protocol log" do
      let(:log) { response.parsed_body.at_css("#protocol-live-log") }
      let(:log_data) { log.at_css("[data-controller='protocol-log']") }

      before { sign_in admin }

      context "when the game is finished and has events" do
        let_it_be(:logged_game) { create(:game, result: "peace_victory") }
        let_it_be(:seated) { create(:game_participation, game: logged_game, player: player, seat: 4, role: nil) }
        let_it_be(:nomination) { create(:game_protocol_event, game: logged_game, position: 2, kind: "nominate", actor_seat: 4, target_seats: [ 6 ]) }
        let_it_be(:note) { create(:game_protocol_event, game: logged_game, position: 1, kind: "note", actor_seat: 4) }

        before { get edit_judge_protocol_path(logged_game) }

        it "shows the block under the protocol form" do
          expect(response.parsed_body.css("form + #protocol-live-log")).to be_present
        end

        it "titles the block" do
          expect(log.at_css("h2").text.strip).to eq(I18n.t("live_protocols.screen.review.title"))
        end

        it "passes the events in position order" do
          expect(JSON.parse(log_data["data-protocol-log-events-value"]).pluck("kind")).to eq(%w[note nominate])
        end

        it "passes the seated players" do
          expect(JSON.parse(log_data["data-protocol-log-players-value"]))
            .to eq([ { "seat" => 4, "name" => "Тестовый", "role_code" => nil, "status" => "alive" } ])
        end

        it "passes the screen texts with the summary" do
          expect(JSON.parse(log_data["data-protocol-log-texts-value"]).dig("summary", "pick"))
            .to eq(I18n.t("live_protocols.screen.summary.pick"))
        end
      end

      context "when the game is finished without events" do
        let_it_be(:quiet_game) { create(:game, result: "draw") }

        before { get edit_judge_protocol_path(quiet_game) }

        it "leaves the block out" do
          expect(log).to be_nil
        end
      end

      context "when the game is in progress with events" do
        let_it_be(:running_game) { create(:game, result: "in_progress") }
        let_it_be(:running_event) { create(:game_protocol_event, game: running_game, position: 1) }

        before { get edit_judge_protocol_path(running_game) }

        it "leaves the block out" do
          expect(log).to be_nil
        end
      end

      context "when saving the finished game fails" do
        let_it_be(:failing_game) { create(:game, result: "mafia_victory") }
        let_it_be(:failing_event) { create(:game_protocol_event, game: failing_game, position: 1) }

        before do
          patch judge_protocol_path(failing_game), params: {
            game: { game_number: "", played_on: "2025-01-01", result: "mafia_victory", competition_id: competition.id },
            participations: valid_participations_params
          }
        end

        it "keeps the block on the form shown again" do
          expect(log).to be_present
        end
      end

      context "when saving a finished result for a running game fails" do
        let_it_be(:still_running_game) { create(:game, result: "in_progress") }
        let_it_be(:running_event) { create(:game_protocol_event, game: still_running_game, position: 1) }

        before do
          patch judge_protocol_path(still_running_game), params: {
            game: { game_number: "", played_on: "2025-01-01", result: "mafia_victory", competition_id: competition.id },
            participations: valid_participations_params
          }
        end

        it "leaves the block out, since the game is still running" do
          expect(log).to be_nil
        end
      end

      context "when reopening a finished game fails to save" do
        let_it_be(:reopened_game) { create(:game, result: "mafia_victory") }
        let_it_be(:reopened_event) { create(:game_protocol_event, game: reopened_game, position: 1) }

        before do
          patch judge_protocol_path(reopened_game), params: {
            game: { game_number: "", played_on: "2025-01-01", result: "in_progress", competition_id: competition.id },
            participations: valid_participations_params
          }
        end

        it "keeps the block, since the game is still finished" do
          expect(log).to be_present
        end
      end
    end

    context "with a saved game number" do
      let(:saved_game) { create(:game) }

      before do
        sign_in admin
        get edit_judge_protocol_path(saved_game)
      end

      it "does not look up the next game number" do
        assert_select "[data-controller='next-game-number'], #game_number_hint", count: 0
      end
    end

    let_it_be(:game) { create(:game, game_number: 50, games_total: 60, judge: "Судья", hide_game_info: true) }
    let_it_be(:participation) { create(:game_participation, game: game, player: player, seat: 1, best_move_seats: [ 3, 7 ]) }

    context "when user is admin" do
      before do
        sign_in admin
        get edit_judge_protocol_path(game)
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "offers a draw result with its label" do
        assert_select "label", text: /#{I18n.t("activerecord.attributes.game.results.draw")}/ do
          assert_select "input[type=radio][name='game[result]'][value=draw]"
        end
      end

      it "renders the edit form with game data" do
        expect(response.body).to include(I18n.t("game_protocols.edit.title"))
      end

      # The suggestion list is rendered once per page and cloned by player_select_controller while a menu is open.
      it "renders the player options template once" do
        expect(response.body.scan(%(id="player-options")).size).to eq(1)
      end

      it "pre-fills the player name" do
        expect(response.body).to include("Тестовый")
      end

      it "renders no best move seat selects" do
        assert_select "select[name='participations[1][best_move_seats][]']", count: 0
      end

      context "with the overlay link" do
        let(:block) { response.parsed_body.at_css("[data-controller='clipboard']") }

        it "shows the absolute overlay URL of the game's table in a read-only input" do
          expect(block.at_css("input[readonly][data-clipboard-target='source']")["value"]).to eq(overlay_url)
        end

        it "renders the copy button" do
          expect(block.at_css("button[type='button'][data-action='click->clipboard#copy'][data-clipboard-target='button']").text.strip)
            .to eq(I18n.t("game_protocols.edit.overlay_link.copy"))
        end

        it "links to the table overlay in a new tab" do
          expect(block.at_css("a[target='_blank'][href='#{overlay_url}']")).to be_present
        end

        it "links to the overlay of this game alone in a new tab" do
          expect(block.at_css("a[target='_blank'][href='#{overlay_game_url(game)}']").text.strip)
            .to eq(I18n.t("game_protocols.edit.overlay_link.game_only"))
        end

        it "keeps the link out of the protocol form" do
          expect(response.parsed_body.css("form [data-controller='clipboard']")).to be_empty
        end
      end

      it "renders a checkbox per display setting, reflecting the stored value" do
        checkboxes = %w[hide_roles hide_game_info hide_table_info hide_host_state].map do |setting|
          response.parsed_body.at_css("input[type='checkbox'][name='game[#{setting}]']").key?("checked")
        end
        expect(checkboxes).to eq([ false, true, false, false ])
      end

      it "renders the games_total input next to the game number" do
        expect(response.parsed_body.css("#game_game_number, #game_games_total").map { |input| input["name"] })
          .to eq(%w[game[game_number] game[games_total]])
      end
    end

    context "when user is judge" do
      before do
        sign_in judge
        get edit_judge_protocol_path(game)
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "renders the edit form with game data" do
        expect(response.body).to include(I18n.t("game_protocols.edit.title"))
      end
    end

    context "when game has legacy participations without seats" do
      let!(:legacy_game) { create(:game, game_number: 50) }
      let!(:legacy_participation) { create(:game_participation, game: legacy_game, player: player, seat: nil) }

      before do
        sign_in admin
        get edit_judge_protocol_path(legacy_game)
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "shows the legacy player in the form" do
        expect(response.body).to include("Тестовый")
      end
    end

    context "when user is regular user" do
      let(:user) { create(:user) }

      before do
        sign_in user
        get edit_judge_protocol_path(game)
      end

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is not signed in" do
      before { get edit_judge_protocol_path(game) }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "PATCH /judge/protocols/:id" do
    let!(:game) { create(:game, game_number: 51, judge: "Старый") }
    let!(:participation) { create(:game_participation, game: game, player: player, seat: 1) }

    context "when user is admin" do
      before { sign_in admin }

      context "with valid params" do
        it "updates the game and redirects to show when finished" do
          patch judge_protocol_path(game), params: {
            game: { game_number: 51, judge: "Новый", result: "peace_victory" },
            participations: valid_participations_params
          }
          expect(response).to redirect_to(game_path(game))
          expect(game.reload.judge).to eq("Новый")
        end
      end

      context "with new stage name already used under the same parent" do
        let_it_be(:existing_stage) { create(:competition, :series, parent: competition, name: "Серия 4") }
        let(:update_protocol) do
          -> { patch judge_protocol_path(game), params: { game: { game_number: 51, judge: "Новый", result: "peace_victory", competition_id: competition.id, new_stage_name: "Серия 4" }, participations: valid_participations_params } }
        end

        it "creates no stage" do
          expect { update_protocol.call }.not_to change(Competition, :count)
        end

        it "keeps the stored judge" do
          update_protocol.call
          expect(game.reload.judge).to eq("Старый")
        end

        it "renders the edit form again with the entered judge" do
          update_protocol.call
          expect(response.parsed_body.at_css("input[name='game[judge]']")["value"]).to eq("Новый")
        end

        it "shows that the stage name is taken" do
          update_protocol.call
          expect(response.parsed_body.at_css("[role='alert']").text).to include(I18n.t("game_protocols.stage_name_taken"))
        end
      end

      context "with a new stage and a protocol that fails to save" do
        let(:participations_params) { valid_participations_params.tap { |params| params["1"][:minus] = "-1" } }
        let(:update_protocol) do
          -> { patch judge_protocol_path(game), params: { game: { game_number: 51, judge: "Новый", result: "peace_victory", competition_id: competition.id, stage_id: "", new_stage_name: "Серия 8" }, participations: participations_params } }
        end

        it "creates no stage" do
          expect { update_protocol.call }.not_to change(Competition, :count)
        end

        it "keeps the stored competition" do
          expect { update_protocol.call }.not_to(change { game.reload.competition_id })
        end

        it "keeps the stored judge" do
          update_protocol.call
          expect(game.reload.judge).to eq("Старый")
        end

        it "keeps the entered stage name" do
          update_protocol.call
          expect(response.parsed_body.at_css("input[name='game[new_stage_name]']")["value"]).to eq("Серия 8")
        end
      end

      context "when the game is already finished" do
        before do
          game.update!(result: "peace_victory")
          patch judge_protocol_path(game), params: {
            game: { game_number: 51, result: "mafia_victory" },
            participations: valid_participations_params
          }
        end

        it "redirects to the game page" do
          expect(response).to redirect_to(game_path(game))
        end

        it "corrects the result" do
          expect(game.reload.result).to eq("mafia_victory")
        end
      end

      context "with a negative minus" do
        let(:participations_params) { valid_participations_params.tap { |params| params["1"][:minus] = "-1" } }

        before do
          patch judge_protocol_path(game), params: { game: { game_number: 51 }, participations: participations_params }
        end

        it "renders the form with the validation error" do
          expect([ response.status, response.body ]).to match([ 422, a_string_including("Минус может иметь значение большее или равное 0") ])
        end

        it "does not store the minus" do
          expect(participation.reload.minus).to eq(0)
        end
      end

      context "with every field of the last seat filled" do
        let(:last_seat) do
          { player_name: "Последний", role_code: "don", plus: "2", minus: "0.5", best_move: "0.25", notes: "Заметка", status: "voted_out" }
        end

        before do
          patch judge_protocol_path(game), params: { game: { game_number: 51 }, participations: valid_participations_params.merge("10" => last_seat) }
        end

        it "stores them" do
          expect(game.game_participations.find_by(seat: 10)).to have_attributes(
            role_code: "don", plus: 2, minus: 0.5, best_move: 0.25, notes: "Заметка", status: "voted_out"
          )
        end
      end

      context "with every field of the last seat filled and an invalid minus" do
        let(:last_seat) do
          { player_name: "Тестовый", role_code: "don", plus: "2", minus: "-1", best_move: "0.25", notes: "Заметка", status: "voted_out" }
        end
        let(:row) { response.parsed_body.at_css("input[name='participations[10][player_name]']").ancestors("tr").first }

        before do
          params = valid_participations_params.merge("1" => valid_participations_params["10"], "10" => last_seat)
          patch judge_protocol_path(game), params: { game: { game_number: 51 }, participations: params }
        end

        it "keeps the submitted values in the form" do
          expect(%w[player_name plus minus best_move notes].map { |field| row.at_css("input[name='participations[10][#{field}]']")["value"] })
            .to eq(%w[Тестовый 2.0 -1.0 0.25 Заметка])
        end

        it "keeps the submitted role and status in the form" do
          expect(%w[role_code status].map { |field| row.at_css("select[name='participations[10][#{field}]'] option[selected]")["value"] })
            .to eq(%w[don voted_out])
        end
      end

      context "when the participation has a first shoot and best move seats from the live protocol" do
        before do
          participation.update!(first_shoot: true, best_move_seats: [ 3, 7 ])
          patch judge_protocol_path(game), params: { game: { game_number: 51 }, participations: valid_participations_params }
        end

        it "keeps them" do
          expect(participation.reload).to have_attributes(first_shoot: true, best_move_seats: [ 3, 7 ])
        end
      end

      context "with in_progress result" do
        it "redirects to edit instead of show" do
          patch judge_protocol_path(game), params: {
            game: { game_number: 51, result: "in_progress" },
            participations: valid_participations_params
          }
          expect(response).to redirect_to(edit_judge_protocol_path(game))
        end
      end

      context "with invalid game params" do
        it "renders the form with errors" do
          patch judge_protocol_path(game), params: {
            game: { game_number: nil, competition_id: competition.id },
            participations: valid_participations_params
          }
          expect(response).to have_http_status(:unprocessable_content)
        end
      end
    end

    context "when user is judge" do
      before { sign_in judge }

      it "updates the game and redirects to show when finished" do
        patch judge_protocol_path(game), params: {
          game: { game_number: 51, judge: "Новый Ведущий", result: "mafia_victory" },
          participations: valid_participations_params
        }
        expect(response).to redirect_to(game_path(game))
        expect(game.reload.judge).to eq("Новый Ведущий")
      end
    end

    context "when user is regular user" do
      let(:user) { create(:user) }

      before { sign_in user }

      it "returns not found" do
        patch judge_protocol_path(game), params: {
          game: { game_number: 51 },
          participations: valid_participations_params
        }
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is not signed in" do
      it "redirects to sign in" do
        patch judge_protocol_path(game), params: {
          game: { game_number: 51 },
          participations: valid_participations_params
        }
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end
end
