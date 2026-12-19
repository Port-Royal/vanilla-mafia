require "rails_helper"

# The protocol form serves a game typed in from paper, which has a result, and a game to be kept live, which has
# none yet: the live protocol deals the roles and the rest is entered after the game. protocol_layout_controller.js
# switches between the two as the result changes; the server renders the starting one.
RSpec.describe "Judge::Protocols layout" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:competition) { create(:competition, :series) }
  let_it_be(:role) { create(:role, code: "don", name: "Дон") }
  let_it_be(:peace) { create(:role, code: "peace", name: "Мирный") }
  let_it_be(:player) { create(:player, name: "Тестовый") }

  let(:html) { response.parsed_body }
  let(:first_row) { html.at_css("input[name='participations[1][player_name]']").ancestors("tr").first }
  let(:finished_only_cells) { first_row.css("[data-protocol-layout-target='finished']") }
  let(:finished_only_controls) { finished_only_cells.css("[name]") }
  let(:first_shoot_header) { html.css("th").find { |th| th.text.strip == I18n.t("games.redesign.first_shoot") } }

  def player_only_params(names = { "1" => "Тестовый" })
    (1..10).to_h { |seat| [ seat.to_s, { player_name: names.fetch(seat.to_s, "") } ] }
  end

  def full_params(first_shoot_seat: nil)
    (1..10).to_h do |seat|
      [ seat.to_s, { player_name: seat == 1 ? "Тестовый" : "", role_code: seat == 1 ? "don" : "", plus: "1", minus: "0", best_move: "",
                     first_shoot: seat == first_shoot_seat ? "1" : "0", notes: "", status: "alive" } ]
    end
  end

  before { sign_in admin }

  describe "GET /judge/protocols/new" do
    context "when the live protocol toggle is on" do
      before do
        create(:feature_toggle, key: "live_protocol", enabled: true)
        get new_judge_protocol_path
      end

      it "wires the layout switch" do
        expect(html.css("[data-controller~='protocol-layout'] input[name='game[result]'][data-protocol-layout-target='result']").size)
          .to eq(Game.results.size)
      end

      it "switches the layout as the result changes" do
        expect(html.css("input[name='game[result]']").map { |radio| radio["data-action"] }.uniq).to eq([ "change->protocol-layout#update" ])
      end

      # No result is chosen for a new game, so it starts as one to be kept live.
      it "hides every column but the seat and the player" do
        expect(html.css("thead th:not([hidden])").map { |th| th.text.strip })
          .to eq([ I18n.t("game_protocols.form.seat"), I18n.t("game_protocols.form.player") ])
      end

      it "hides the row's result cells" do
        expect(finished_only_cells.map { |cell| cell.key?("hidden") }).to eq([ true ] * 7)
      end

      # A disabled field is not posted, so it cannot save a blank over a stored value.
      it "disables the hidden fields" do
        expect(finished_only_controls.map { |control| control.key?("disabled") }.uniq).to eq([ true ])
      end

      it "leaves the player field enabled" do
        expect(first_row.at_css("input[name='participations[1][player_name]']")).not_to have_attribute("disabled")
      end
    end

    context "when the live protocol toggle is off" do
      before { get new_judge_protocol_path }

      # The form is then the only protocol of a game in progress, roles and results included.
      it "shows the full table" do
        expect(html.css("thead th[hidden]")).to be_empty
      end

      it "does not wire the layout switch" do
        expect(html.css("[data-controller~='protocol-layout']")).to be_empty
      end

      it "enables every field" do
        expect(first_row.css("[name][disabled]")).to be_empty
      end
    end

    context "with any toggle" do
      before { get new_judge_protocol_path }

      it "shows the first killed column" do
        expect(first_shoot_header.at_css("abbr")["title"]).to eq(I18n.t("games.redesign.first_shoot_full"))
      end

      it "names each first killed box by its seat" do
        expect(html.css("input[type='checkbox'][name$='[first_shoot]']").map { |box| box["aria-label"] })
          .to eq((1..10).map { |seat| I18n.t("game_protocols.form.first_shoot_seat", seat:) })
      end

      it "posts the first killed as a box, unmarked by default" do
        expect(first_row.css("[name='participations[1][first_shoot]']").map { |input| [ input["type"], input["value"], input.key?("checked") ] })
          .to eq([ [ "hidden", "0", false ], [ "checkbox", "1", false ] ])
      end

      # One first killed per game: marking a seat takes the mark off the others.
      it "makes the first killed boxes a single choice" do
        expect(html.css("[data-controller~='single-choice'] input[type='checkbox'][data-single-choice-target='choice']").size).to eq(10)
      end

      it "moves Tab down the player column" do
        expect(html.css("[data-controller~='player-column'] input[data-player-column-target='input'][data-action~='keydown->player-column#tab']").size)
          .to eq(10)
      end

      # The suggestion menu sees the key first, so Tab can take the highlighted player before focus moves on.
      it "lets the suggestions see Tab before the column does" do
        expect(first_row.at_css("input[name='participations[1][player_name]']")["data-action"])
          .to match(/keydown->player-select#onKeydown.*keydown->player-column#tab/)
      end
    end
  end

  describe "GET /judge/protocols/:id/edit" do
    before { create(:feature_toggle, key: "live_protocol", enabled: true) }

    context "with a game in progress" do
      let_it_be(:game) { create(:game, result: "in_progress") }

      before { get edit_judge_protocol_path(game) }

      it "shows the reduced layout" do
        expect(html.css("thead th:not([hidden])").size).to eq(2)
      end
    end

    context "with a finished game typed in from paper" do
      let_it_be(:game) { create(:game, result: "draw") }
      let_it_be(:killed) { create(:game_participation, game: game, player: player, seat: 1, first_shoot: true) }

      before { get edit_judge_protocol_path(game) }

      it "shows the full table" do
        expect(html.css("thead th[hidden]")).to be_empty
      end

      it "enables the result fields" do
        expect(finished_only_controls.map { |control| control.key?("disabled") }.uniq).to eq([ false ])
      end

      it "marks the first killed" do
        expect(first_row.at_css("input[type='checkbox'][name='participations[1][first_shoot]']")).to have_attribute("checked")
      end
    end

    context "with a finished game kept in the live protocol" do
      let_it_be(:game) { create(:game, result: "draw") }
      let_it_be(:killed) { create(:game_participation, game: game, player: player, seat: 1, first_shoot: true) }
      let_it_be(:event) { create(:game_protocol_event, game: game) }
      let(:box) { first_row.at_css("[data-part='first-shoot'] input[type='checkbox']") }

      before { get edit_judge_protocol_path(game) }

      # The journal marks the first killed on a first-night kill, so the form shows its mark and posts nothing.
      it "shows the journal's mark read only" do
        expect([ box.key?("checked"), box.key?("disabled"), box["name"] ]).to eq([ true, true, nil ])
      end

      # A disabled control gets no hover and is skipped by Tab, so the reason sits on the cell and in described-by text.
      it "says on the cell that the journal keeps it" do
        expect(first_row.at_css("[data-part='first-shoot']")["title"]).to eq(I18n.t("game_protocols.first_shoot_from_journal"))
      end

      it "tells screen readers that the journal keeps it" do
        expect(html.at_css("##{box['aria-describedby']}.sr-only").text.strip).to eq(I18n.t("game_protocols.first_shoot_from_journal"))
      end

      it "keeps no title on the disabled box" do
        expect(box).not_to have_attribute("title")
      end

      it "names the box by its seat" do
        expect(box["aria-label"]).to eq(I18n.t("game_protocols.form.first_shoot_seat", seat: 1))
      end
    end
  end

  describe "POST /judge/protocols" do
    let(:game_params) { { game_number: 5, played_on: "2026-01-15", competition_id: competition.id } }
    let(:created) { Game.last.game_participations.find_by(seat: 1) }

    context "with a game to be kept live" do
      before do
        create(:feature_toggle, key: "live_protocol", enabled: true)
        post judge_protocols_path, params: { game: game_params.merge(result: "in_progress"), participations: player_only_params }
      end

      it "opens the live protocol" do
        expect(response).to redirect_to(live_judge_protocol_path(Game.last))
      end

      # The roles are dealt in the live protocol.
      it "seats the player without a role" do
        expect([ created.player, created.role_code ]).to eq([ player, nil ])
      end
    end

    context "with a finished game typed in from paper" do
      before { post judge_protocols_path, params: { game: game_params.merge(result: "draw"), participations: full_params(first_shoot_seat: 1) } }

      it "saves the first killed" do
        expect(created).to have_attributes(first_shoot: true, role_code: "don")
      end
    end

    context "with the reduced form refused" do
      before do
        create(:feature_toggle, key: "live_protocol", enabled: true)
        post judge_protocols_path, params: { game: game_params.merge(game_number: "", result: "in_progress"), participations: player_only_params }
      end

      # As on a new form: the roles it did not post start as peaceful when a result is chosen.
      it "keeps the default role in the hidden field" do
        expect(first_row.at_css("select[name='participations[1][role_code]'] option[selected]")["value"]).to eq("peace")
      end
    end

    context "with two first killed" do
      let(:participations) { full_params(first_shoot_seat: 1).merge("2" => full_params["1"].merge(player_name: "Другой", first_shoot: "1")) }

      before { post judge_protocols_path, params: { game: game_params.merge(result: "draw"), participations: } }

      it "refuses the protocol" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the reason" do
        expect(response.body).to include(I18n.t("game_protocols.first_shoot_taken"))
      end

      it "keeps both marks in the form" do
        expect(html.css("input[type='checkbox'][name$='[first_shoot]'][checked]").map { |box| box["name"] })
          .to eq(%w[participations[1][first_shoot] participations[2][first_shoot]])
      end
    end
  end

  describe "PATCH /judge/protocols/:id" do
    let_it_be(:game) { create(:game, result: "in_progress", game_number: 9) }
    let!(:seated) do
      create(:game_participation, game:, player:, seat: 1, role_code: "don", plus: 2, minus: 1, best_move: 0.5, notes: "Было",
                                  status: "voted_out", first_shoot: true)
    end

    context "with the reduced form of a game kept live" do
      before { patch judge_protocol_path(game), params: { game: { game_number: 9, result: "in_progress" }, participations: player_only_params } }

      it "keeps the results it does not post" do
        expect(seated.reload).to have_attributes(role_code: "don", plus: 2, minus: 1, best_move: 0.5, notes: "Было", status: "voted_out", first_shoot: true)
      end
    end

    context "with the reduced form refused" do
      let(:row) { first_row }

      before do
        patch judge_protocol_path(game), params: { game: { game_number: "", result: "in_progress" }, participations: player_only_params }
      end

      # Switching to a result shows the stored values again rather than blanks that a submit would save.
      it "keeps the stored results in the hidden fields" do
        expect([ row.at_css("select[name='participations[1][role_code]'] option[selected]")["value"],
                 row.at_css("input[name='participations[1][plus]']")["value"],
                 row.at_css("input[name='participations[1][notes]']")["value"],
                 row.at_css("input[type='checkbox'][name='participations[1][first_shoot]']").key?("checked") ])
          .to eq([ "don", "2.0", "Было", true ])
      end
    end

    context "with the full form of a finished game" do
      before do
        patch judge_protocol_path(game), params: { game: { game_number: 9, result: "draw" }, participations: full_params(first_shoot_seat: nil) }
      end

      it "takes the first killed mark off" do
        expect(seated.reload.first_shoot).to be false
      end
    end
  end
end
