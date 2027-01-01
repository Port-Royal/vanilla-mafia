require "rails_helper"

RSpec.describe "Games#overlay" do
  let_it_be(:competition) { create(:competition, :series) }
  let_it_be(:role_sheriff) { create(:role, code: "sheriff", name: "Шериф") }
  let_it_be(:role_don) { create(:role, code: "don", name: "Дон") }
  let_it_be(:player_one) { create(:player, name: "Алексей") }
  let_it_be(:player_two) { create(:player, name: "Борис") }

  let_it_be(:game) do
    create(:game, game_number: 1, competition: competition, judge: "Судья")
  end

  let_it_be(:participation_one) do
    create(:game_participation, game: game, player: player_one, seat: 1, role_code: "sheriff")
  end

  let_it_be(:participation_two) do
    create(:game_participation, game: game, player: player_two, seat: 2, role_code: "don")
  end

  describe "GET /games/:id/overlay" do
    it "renders the overlay page" do
      get overlay_game_path(game)

      expect(response).to have_http_status(:ok)
    end

    it "uses the overlay layout" do
      get overlay_game_path(game)

      expect(response.body).not_to include("Vanilla Mafia")
      expect(response.body).to include("game-overlay")
    end

    it "renders a card per seat (10 cards)" do
      get overlay_game_path(game)

      (1..10).each do |seat|
        expect(response.body).to include(%(id="seat-#{seat}"))
      end
    end

    context "with the full-canvas layout" do
      let(:document) { response.parsed_body }
      let(:header_slots) { document.css(".overlay-header > div").map { |slot| slot["id"] } }
      let(:tile_ids) { document.css(".overlay-tiles > .overlay-tile").map { |tile| tile["id"] } }
      let(:night_icon_paths) { ->(icon_of) { %w[shots don sheriff].map { |row| icon_of.(row).at_xpath(".//*[local-name()='path']")["d"] } } }
      let(:rendered_icon) { ->(row) { document.at_css("#overlay-night [data-row='#{row}'] .overlay-night-icon svg") } }
      let(:icon_file) { ->(row) { Nokogiri::XML(Rails.root.join("app/assets/images/overlay/night/#{row}.svg").read).root } }

      before { get overlay_game_path(game) }

      it "uses the transparent overlay layout instead of the site one" do
        expect(document.at_css("body")["class"]).to eq("bg-transparent")
      end

      it "renders the overlay as a full canvas" do
        expect(document.css("#game-overlay.overlay-canvas").size).to eq(1)
      end

      it "renders the left corner, the host state plate in the centre and the info block on the right" do
        expect(header_slots).to eq(%w[overlay-header-start overlay-host-state overlay-info])
      end

      it "puts the nominees above the night block in the left corner" do
        expect(document.css("#overlay-header-start > div").map { |block| block["id"] }).to eq(%w[overlay-nominees overlay-night])
      end

      it "puts the left corner on the shared backing" do
        expect(document.at_css("#overlay-header-start")["class"].split).to include("overlay-backing")
      end

      it "draws each night row's icon from its asset file" do
        expect(night_icon_paths.(rendered_icon)).to eq(night_icon_paths.(icon_file))
      end

      it "lists the table, the game, the tournament and the judge in the info block" do
        expect(document.css("#overlay-info > .overlay-info-row").map { |row| row["id"] })
          .to eq(%w[overlay-table-row overlay-game-row overlay-tournament-row overlay-judge-row])
      end

      it "renders every seat card as a fixed-aspect tile in the bottom row" do
        expect(tile_ids).to eq((1..10).map { |seat| "seat-#{seat}" })
      end
    end

    context "with the info block" do
      let_it_be(:info_competition) { create(:competition, name: "Кубок Осени") }

      let(:document) { response.parsed_body }
      let(:shown_rows) do
        document.css("#overlay-info > .overlay-info-row:not([hidden])").map do |row|
          row.css(".overlay-info-label, .overlay-info-value").map { |cell| cell.text.strip }
        end
      end
      let(:overlay) { document.at_css("#game-overlay") }

      before { get overlay_game_path(header_game) }

      context "when the table number and the judge are set" do
        let_it_be(:header_game) do
          create(:game, game_number: 3, games_total: 8, competition: info_competition, table_number: 2, judge: "Кузнецов")
        end

        it "shows the table, the game number out of the total, the tournament and the judge" do
          expect(shown_rows).to eq([ %w[Стол 2], %w[Игра 3/8], [ "Турнир", "Кубок Осени" ], %w[Судья Кузнецов] ])
        end

        it "keeps the game number and the total for live updates" do
          expect(document.at_css("#overlay-game-number").to_h).to include(
            "data-game-overlay-target" => "gameNumber", "data-number" => "3", "data-total" => "8"
          )
        end

        it "keeps the tournament for live updates" do
          expect(document.at_css("#overlay-tournament")["data-game-overlay-target"]).to eq("tournament")
        end
      end

      context "when the table number and the judge are blank" do
        let_it_be(:header_game) { create(:game, game_number: 4, competition: info_competition, table_number: nil, judge: "") }

        it "leaves out the table and the judge rows" do
          expect(shown_rows).to eq([ %w[Игра 4], [ "Турнир", "Кубок Осени" ] ])
        end

        it "keeps the empty table and judge slots for live updates" do
          expect(%w[overlay-table overlay-judge].map { |id| document.at_css("##{id}").text }).to eq([ "", "" ])
        end

        it "keeps an empty total for live updates" do
          expect(document.at_css("#overlay-game-number")["data-total"]).to eq("")
        end
      end

      context "with live update targets" do
        let_it_be(:header_game) { create(:game, game_number: 5, competition: info_competition) }

        it "exposes the game number template for the overlay controller" do
          expect(overlay["data-game-overlay-game-of-total-template-value"]).to eq("%NUMBER%/%TOTAL%")
        end

        it "marks the table and judge values as controller targets" do
          expect(%w[overlay-table overlay-judge].map { |id| document.at_css("##{id}")["data-game-overlay-target"] }).to eq(%w[table judge])
        end
      end
    end

    it "displays player names inside their cards" do
      get overlay_game_path(game)

      expect(response.body).to include("Алексей")
      expect(response.body).to include("Борис")
    end

    it "renders a default photo placeholder for players without an attached photo" do
      get overlay_game_path(game)

      expect(response.body).to include(Player::DEFAULT_PHOTO_PATH)
    end

    context "with player tiles" do
      let_it_be(:role_mafia) { create(:role, code: "mafia", name: "Мафия") }
      let_it_be(:role_peace) { create(:role, code: "peace", name: "Мирный") }
      let_it_be(:tile_game) { create(:game, game_number: 7, competition: competition) }

      let_it_be(:tile_participations) do
        [
          [ 1, "sheriff", :alive ],
          [ 2, "don", :killed_by_mafia ],
          [ 3, "mafia", :voted_out ],
          [ 4, "peace", :banned ],
          [ 5, nil, :alive ]
        ].each do |seat, role_code, status|
          create(:game_participation, game: tile_game, player: create(:player, name: "Игрок #{seat}"),
                                      seat: seat, role_code: role_code, status: status)
        end
      end

      let(:document) { response.parsed_body }
      let(:tile) { ->(seat) { document.at_css("#seat-#{seat}") } }
      let(:badge) { ->(seat) { tile.(seat).at_css(".overlay-role-badge") } }
      let(:status_icon) { ->(seat) { tile.(seat).at_css(".overlay-status-icon svg") } }

      before { get overlay_game_path(tile_game) }

      { 1 => [ "Ш", "sheriff" ], 2 => [ "Д", "don" ], 3 => [ "М", "mafia" ] }.each do |seat, (letter, role)|
        it "shows the #{letter} badge on seat #{seat}" do
          expect(badge.(seat).text.strip).to eq(letter)
        end

        it "colours the badge on seat #{seat} as #{role}" do
          expect(badge.(seat)["data-role"]).to eq(role)
        end
      end

      it "shows no badge for a civilian" do
        expect([ badge.(4).text.strip, badge.(4)["data-role"] ]).to eq([ "", nil ])
      end

      it "shows no badge for a player without a role" do
        expect([ badge.(5).text.strip, badge.(5)["data-role"] ]).to eq([ "", nil ])
      end

      it "renders no role icons" do
        expect(document.css(".overlay-tile img[src*='roles/']")).to be_empty
      end

      { 2 => "killed_by_mafia", 3 => "voted_out", 4 => "banned" }.each do |seat, status|
        context "when the player is #{status}" do
          it "shows the #{status} icon" do
            expect(status_icon.(seat)["data-status"]).to eq(status)
          end

          it "dims the tile" do
            expect(tile.(seat)["class"]).to include("overlay-tile--eliminated")
          end
        end
      end

      context "when the player is alive" do
        it "shows no status icon" do
          expect(status_icon.(1)).to be_nil
        end

        it "does not dim the tile" do
          expect(tile.(1)["class"]).not_to include("overlay-tile--eliminated")
        end
      end

      it "renders no status pill" do
        expect(document.text).not_to include(I18n.t("games.overlay.status.alive"))
      end

      it "shows the seat number and the nickname in the bottom row" do
        expect(%w[.overlay-seat .overlay-name].map { |cell| tile.(1).at_css(".overlay-bottom #{cell}").text.strip }).to eq([ "1", "Игрок 1" ])
      end

      it "fills the tile body with the photo" do
        expect(tile.(1).at_css(".overlay-photo img")["class"]).to include("object-cover")
      end

      context "with an empty seat" do
        it "shows the default photo, the seat number and no name" do
          expect([
            tile.(6).at_css(".overlay-photo img")["src"],
            tile.(6).at_css(".overlay-seat").text.strip,
            tile.(6).at_css(".overlay-name").text.strip,
            badge.(6).text.strip,
            status_icon.(6)
          ]).to eq([ Player::DEFAULT_PHOTO_PATH, "6", "", "", nil ])
        end

        it "does not dim the tile" do
          expect(tile.(6)["class"]).not_to include("overlay-tile--eliminated")
        end
      end

      it "exposes the status icon templates for live updates" do
        expect(document.css("template[data-game-overlay-target='statusIconTemplate']").map { |t| t["data-status"] })
          .to eq(%w[killed_by_mafia voted_out banned])
      end

      it "exposes the role badge letters and the default photo for live updates" do
        expect(document.at_css("#game-overlay").to_h).to include(
          "data-game-overlay-role-badges-value" => { sheriff: "Ш", don: "Д", mafia: "М" }.to_json,
          "data-game-overlay-default-photo-value" => Player::DEFAULT_PHOTO_PATH
        )
      end

      context "with the best move strip" do
        let(:strip_cells) do
          ->(seat) { tile.(seat).css(".overlay-best-move .overlay-best-move-cell").map { |cell| [ cell.text.strip, cell["data-colour"] ] } }
        end

        before do
          owner_participation.update!(best_move_seats: best_move_seats)
          get overlay_game_path(tile_game)
        end

        let(:owner_participation) { tile_game.game_participations.find_by(seat: 4) }

        context "when every named seat is mafia" do
          let(:best_move_seats) { [ 2, 3 ] }

          it "shows black cells" do
            expect(strip_cells.(4)).to eq([ %w[2 black], %w[3 black] ])
          end
        end

        context "when every named seat is a civilian" do
          let(:best_move_seats) { [ 1, 5 ] }

          it "shows red cells, a role-less seat staying neutral" do
            expect(strip_cells.(4)).to eq([ %w[1 red], %w[5 neutral] ])
          end
        end

        context "when the guess is mixed" do
          let(:best_move_seats) { [ 2, 1, 8 ] }

          it "colours each cell by the named player's role" do
            expect(strip_cells.(4)).to eq([ %w[2 black], %w[1 red], %w[8 neutral] ])
          end
        end

        context "when no seats are named" do
          let(:best_move_seats) { nil }

          it "renders an empty strip" do
            expect(tile.(4).at_css(".overlay-best-move").children).to be_empty
          end
        end

        context "with live update data" do
          let(:best_move_seats) { [ 2 ] }

          it "exposes seat roles and role colours" do
            expect(document.at_css("#game-overlay").to_h).to include(
              "data-game-overlay-seat-roles-value" => { "1" => "sheriff", "2" => "don", "3" => "mafia", "4" => "peace" }.to_json,
              "data-game-overlay-best-move-colours-value" => GamesHelper::OVERLAY_BEST_MOVE_COLOURS.to_json
            )
          end
        end
      end
    end

    it "includes ActionCable subscription data for the game" do
      get overlay_game_path(game)

      expect(response.body).to include(game.id.to_s)
    end

    context "with an unseated legacy participation" do
      let_it_be(:legacy_game) { create(:game, game_number: 9, competition: competition) }
      let_it_be(:seated) { create(:game_participation, game: legacy_game, player: player_one, seat: 1, role_code: "sheriff") }
      let_it_be(:unseated) { create(:game_participation, game: legacy_game, player: player_two, seat: nil, role_code: "don") }

      before { get overlay_game_path(legacy_game) }

      it "renders the overlay" do
        expect(response).to have_http_status(:ok)
      end

      it "keeps the unseated participation out of the seat roles" do
        expect(response.parsed_body.at_css("#game-overlay")["data-game-overlay-seat-roles-value"]).to eq({ "1" => "sheriff" }.to_json)
      end
    end

    it "returns not found for non-existent game" do
      get overlay_game_path(slug: "nonexistent-slug")

      expect(response).to have_http_status(:not_found)
    end

    context "with display settings" do
      let(:canvas_classes) { response.parsed_body.at_css("#game-overlay")["class"].split }
      let(:flags) { %w[overlay-canvas--hide-roles overlay-canvas--hide-game-info overlay-canvas--hide-table-info overlay-canvas--hide-host-state] }

      before do
        game.update!(settings)
        get overlay_game_path(game)
      end

      context "when nothing is hidden" do
        let(:settings) { {} }

        it "hides no block" do
          expect(canvas_classes & flags).to be_empty
        end
      end

      {
        hide_roles: "overlay-canvas--hide-roles",
        hide_game_info: "overlay-canvas--hide-game-info",
        hide_table_info: "overlay-canvas--hide-table-info",
        hide_host_state: "overlay-canvas--hide-host-state"
      }.each do |setting, css_class|
        context "when #{setting} is on" do
          let(:settings) { { setting => true } }

          it "marks the canvas with #{css_class} only" do
            expect(canvas_classes & flags).to eq([ css_class ])
          end
        end
      end
    end

    # The page renders the plate hidden; game_overlay_controller.js fills it from the stored state and ticks the timer.
    context "with the host state" do
      let(:canvas) { response.parsed_body.at_css("#game-overlay") }
      let(:plate) { response.parsed_body.at_css("#overlay-host-state") }
      let(:labels) { JSON.parse(canvas["data-game-overlay-host-state-labels-value"]) }

      context "when MafHost reported one" do
        let(:now) { Time.utc(2026, 12, 2, 18, 21) }
        let(:timer) { { "mode" => "speech", "remaining_ms" => 42_000, "total_ms" => 60_000, "running" => true } }

        before do
          travel_to now
          create(:game_host_state, game:, phase: "day", timer:, speaker_seat: 2, sent_at: now - 3.seconds, received_at: now - 2.5.seconds)
          get overlay_game_path(game)
        end

        it "hands the state over with its age on the server" do
          expect(JSON.parse(canvas["data-game-overlay-host-state-value"]))
            .to eq("phase" => "day", "timer" => timer, "speaker_seat" => 2, "age_ms" => 2500)
        end

        it "renders the plate hidden in the header, between the corners" do
          expect(response.parsed_body.css(".overlay-header > [id]").map { |block| [ block["id"], block.key?("hidden") ] })
            .to eq([ [ "overlay-header-start", false ], [ "overlay-host-state", true ], [ "overlay-info", false ] ])
        end
      end

      context "when there is none" do
        before { get overlay_game_path(game) }

        it "hands over an empty state" do
          expect(canvas["data-game-overlay-host-state-value"]).to eq("{}")
        end

        it "still renders the hidden plate" do
          expect(plate.key?("hidden")).to be(true)
        end
      end

      context "with the labels" do
        before { get overlay_game_path(game) }

        it "names the phases and the known timer modes" do
          expect(labels).to eq(
            "phases" => { "deal" => "Раздача", "day" => "День", "night" => "Ночь", "pause" => "Техническая пауза" },
            "modes" => { "speech" => "Речь", "defence" => "Оправдание", "leaving" => "Прощальная речь", "deal" => "Договорка" }
          )
        end
      end
    end

    context "with legacy URL parameters" do
      let(:document) { response.parsed_body }

      before do
        get overlay_game_path(game, font_size: "24", color: "ff0000", hide_roles: "1", hide_seats: "1", hide_status: "1")
      end

      it "ignores the custom style" do
        expect(document.at_css("#game-overlay")["style"]).to be_nil
      end

      it "hides no block" do
        expect(document.at_css("#game-overlay")["class"]).not_to include("--hide-")
      end

      it "still renders role badges, status icons and seat cells" do
        expect(%w[.overlay-role-badge .overlay-status-icon .overlay-seat].map { |css| document.css(css).size }).to eq([ 10, 10, 10 ])
      end
    end
  end

  describe "nominees on load" do
    let(:nominated_game) { create(:game, hide_roles:) }
    let(:hide_roles) { false }
    let(:cells) { response.parsed_body.css("#overlay-nominees .overlay-night-cell").map { |cell| [ cell.text.strip, cell["data-colour"] ] } }

    before do
      %w[mafia peace].each { |code| create(:role, code:) unless Role.exists?(code:) }
      create(:game_participation, game: nominated_game, seat: 5, role_code: "mafia")
      create(:game_participation, game: nominated_game, seat: 3, role_code: "peace")
      create(:game_protocol_event, game: nominated_game, position: 1, kind: "nominate", actor_seat: 1, target_seats: [ 5 ])
      create(:game_protocol_event, game: nominated_game, position: 2, kind: "nominate", actor_seat: 2, target_seats: [ 3 ])
      get overlay_game_path(nominated_game)
    end

    it "lists them in nomination order in their team's colour" do
      expect(cells).to eq([ %w[5 black], %w[3 red] ])
    end

    it "sits in the left corner of the header" do
      expect(response.parsed_body.at_css("#overlay-header-start > #overlay-nominees")).to be_present
    end

    it "shows the block" do
      expect(response.parsed_body.at_css("#overlay-nominees")["hidden"]).to be_nil
    end

    context "when roles are hidden" do
      let(:hide_roles) { true }

      it "shows them in a neutral colour" do
        expect(cells).to eq([ %w[5 neutral], %w[3 neutral] ])
      end
    end
  end

  # The page is drawn in the viewer's language and time zone, the channel answers in the site's.
  describe "the version the page was drawn with" do
    let_it_be(:host_state) { create(:game_host_state, game:) }

    let(:drawn_version) { response.parsed_body.at_css("#game-overlay")["data-game-overlay-version-value"] }
    let(:reported_version) { I18n.with_locale(:ru) { Time.use_zone("UTC") { GameOverlayState.new(Game.find(game.id)).version } } }

    context "with a viewer without preferences" do
      before { get overlay_game_path(game) }

      it "is the one the channel reports while nothing changes" do
        expect(drawn_version).to eq(reported_version)
      end
    end

    context "with a viewer of another language and time zone" do
      before do
        cookies[:tz] = "Pacific/Kiritimati"
        cookies[:locale] = "en"
        get overlay_game_path(game)
      end

      it "draws the page in the viewer's language" do
        expect(response.parsed_body.at_css("html")["lang"]).to eq("en")
      end

      it "is still the one the channel reports" do
        expect(drawn_version).to eq(reported_version)
      end
    end
  end

  describe "with no nominees" do
    before { get overlay_game_path(game) }

    it "hides the block" do
      expect(response.parsed_body.at_css("#overlay-nominees")["hidden"]).not_to be_nil
    end
  end

  describe "night block on load" do
    let(:night_game) { create(:game, hide_roles:) }
    let(:document) { response.parsed_body }
    let(:row) { ->(name) { document.at_css("#overlay-night [data-row='#{name}']") } }
    let(:cells) { ->(name) { row.(name).css(".overlay-night-cell").map { |cell| [ cell.text.strip, cell["data-colour"], cell["data-mark"] ] } } }

    before do
      create(:role, code: "peace") unless Role.exists?(code: "peace")
      create(:game_participation, game: night_game, seat: 5, role_code: "peace")
      create(:game_protocol_event, game: night_game, position: 1, kind: "shot", phase: "night", day_number: 0, target_seats: [ 5 ])
      create(:game_protocol_event, game: night_game, position: 2, kind: "don_check", phase: "night", day_number: 0, target_seats: [ 2 ], metadata: { "result" => "sheriff" })
      create(:game_protocol_event, game: night_game, position: 3, kind: "sheriff_check", phase: "night", day_number: 0, target_seats: [ 4 ], metadata: { "result" => "black" })
      create(:game_protocol_event, game: night_game, position: 4, kind: "miss_shot", phase: "night", day_number: 1, target_seats: [], metadata: { "miss" => "no_shot" })
      create(:game_protocol_event, game: night_game, position: 5, kind: "don_check", phase: "night", day_number: 1, target_seats: [], metadata: { "result" => nil })
      get overlay_game_path(night_game)
    end

    context "when roles are public" do
      let(:hide_roles) { false }

      it "sits in the left of the header" do
        expect(document.at_css("#overlay-header-start > #overlay-night")).to be_present
      end

      it "numbers the nights" do
        expect(row.("nights").css(".overlay-night-number").map(&:text)).to eq(%w[1 2])
      end

      it "shows a shot in the target's colour and a miss as a cross" do
        expect(cells.("shots")).to eq([ [ "5", "red", nil ], [ "×", "empty", nil ] ])
      end

      it "shows the don finding the sheriff and a skipped check" do
        expect(cells.("don")).to eq([ [ "2", "red", "sheriff" ], [ "×", "empty", nil ] ])
      end

      it "keeps the sheriff's row aligned by night" do
        expect(cells.("sheriff")).to eq([ [ "4", "black", nil ], [ "", "none", nil ] ])
      end
    end

    context "when roles are hidden" do
      let(:hide_roles) { true }

      it "shows the shots in a neutral colour" do
        expect(cells.("shots")).to eq([ [ "5", "neutral", nil ], [ "×", "empty", nil ] ])
      end

      it "leaves the checks out of the page" do
        expect([ row.("don"), row.("sheriff") ].map { |node| node.css(".overlay-night-cell").size }).to eq([ 0, 0 ])
      end

      it "hides the check rows" do
        expect([ row.("don")["hidden"], row.("sheriff")["hidden"] ]).not_to include(nil)
      end
    end
  end

  describe "night block with nothing recorded" do
    before { get overlay_game_path(game) }

    it "hides the block" do
      expect(response.parsed_body.at_css("#overlay-night")["hidden"]).not_to be_nil
    end
  end

  describe "fouls on load" do
    let(:fouled_game) { create(:game) }
    let(:pips) { ->(seat) { response.parsed_body.css("#seat-#{seat} .overlay-fouls span").map { |pip| pip["class"] } } }

    before do
      create(:game_protocol_event, game: fouled_game, position: 1, kind: "foul", target_seats: [ 3 ])
      create(:game_protocol_event, game: fouled_game, position: 2, kind: "foul", target_seats: [ 3 ])
      create(:game_protocol_event, game: fouled_game, position: 3, kind: "tech", target_seats: [ 3 ])
      get overlay_game_path(fouled_game)
    end

    it "shows a red bar per foul, then a grey bar per technical foul" do
      expect(pips.(3)).to eq(%w[overlay-foul overlay-foul overlay-tech])
    end

    it "shows nothing on a clean seat" do
      expect(pips.(4)).to eq([])
    end
  end

  describe "phase on load" do
    let(:voting_game) { create(:game) }

    before do
      create(:game_protocol_event, game: voting_game, position: 1, kind: "speaker", actor_seat: nil)
      get overlay_game_path(voting_game)
    end

    it "hands the phase to the overlay controller" do
      expect(response.parsed_body.at_css("#game-overlay")["data-game-overlay-phase-value"]).to eq("voting")
    end
  end
end
