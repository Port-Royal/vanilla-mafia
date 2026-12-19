require "rails_helper"

RSpec.describe "Judge::PaperProtocols" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:season) { create(:competition, :season, name: "Сезон 6") }
  let_it_be(:series) { create(:competition, :series, name: "Серия 3", parent: season) }
  let_it_be(:roles) { %w[peace sheriff mafia don].map { |code| Role.find_or_create_by!(code:) { |role| role.name = code } } }
  let_it_be(:game) do
    create(:game, competition: series, game_number: 2, table_number: 4, played_on: Date.new(2025, 12, 17), judge: "Марина", result: "peace_victory")
  end
  let_it_be(:seat_roles) { { 2 => "sheriff", 3 => "don", 4 => "mafia", 8 => "mafia" } }
  let_it_be(:participations) do
    (1..10).map do |seat|
      create(:game_participation, game:, seat:, player: create(:player, name: "Игрок #{seat}"), role_code: seat_roles.fetch(seat, "peace"),
                                  plus: seat == 6 ? 0.4 : 0, best_move: seat == 6 ? 0.25 : nil)
    end
  end
  let_it_be(:journal) do
    [
      [ "nominate", { actor_seat: 1, target_seats: [ 5 ] } ],
      [ "nominate", { actor_seat: 2, target_seats: [ 6 ] } ],
      [ "vote", { target_seats: [ 5 ], metadata: { "voters" => [ 1, 2, 3, 4, 7, 8 ] } } ],
      [ "vote", { target_seats: [ 6 ], metadata: { "voters" => [ 5, 6, 9, 10 ] } } ],
      [ "round_closed", { target_seats: [ 5 ], metadata: { "outcome" => "leave", "leaders" => [ 5 ] } } ],
      [ "player_left", { target_seats: [ 5 ], metadata: { "reason" => "voted" } } ],
      [ "will", { actor_seat: 5, metadata: { "sheriff" => 2, "red" => [ 1, 6 ], "black" => [ 3 ] } } ],
      [ "foul", { target_seats: [ 7 ] } ],
      [ "foul", { target_seats: [ 7 ] } ],
      [ "tech", { target_seats: [ 9 ] } ],
      [ "shot", { phase: "night", target_seats: [ 1 ] } ],
      [ "player_left", { phase: "night", target_seats: [ 1 ], metadata: { "reason" => "killed" } } ],
      [ "best_move", { day_number: 1, actor_seat: 1, target_seats: [ 3, 4, 8 ] } ],
      [ "miss_shot", { phase: "night", day_number: 1, actor_seat: 3 } ],
      [ "game_finished", { day_number: 2, metadata: { "result" => "peace_victory" } } ]
    ].map { |kind, attributes| create(:game_protocol_event, { game:, kind:, phase: "day", day_number: 0, target_seats: [] }.merge(attributes)) }
  end

  let(:page) { response.parsed_body }
  let(:row) { ->(seat) { page.at_css("#paper-seat-#{seat}") } }
  let(:cells) { ->(selector) { page.css(selector).map { |cell| cell.text.squish } } }

  describe "GET /judge/protocols/:id/paper" do
    context "when signed out" do
      before { get paper_judge_protocol_path(game) }

      it { expect(response).to redirect_to(new_user_session_path) }
    end

    context "when the user cannot manage protocols" do
      before do
        sign_in create(:user)
        get paper_judge_protocol_path(game)
      end

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when a judge opens a game the live protocol finished" do
      before do
        sign_in judge
        get paper_judge_protocol_path(game)
      end

      it "renders the sheet on its own, without the site's layout" do
        expect([ response.status, page.css("#paper-protocol").size, page.css("nav, footer").size ]).to eq([ 200, 1, 0 ])
      end

      it "titles the page with the game" do
        expect(page.at_css("title").text).to eq(I18n.t("paper_protocols.show.title", game: game.full_name, locale: :ru))
      end

      it "offers a print button" do
        expect(page.at_css("button[data-action='click->print#print']").text.strip).to eq("Печать")
      end

      it "fills the header" do
        expect(cells.call(".paper-header .paper-value")).to eq([ "Сезон 6", "Серия 3", "17", "12", "2025", "4", "2" ])
      end

      it "writes each player's name and role" do
        expect([ 1, 2, 3, 4, 5 ].map { |seat| [ row.call(seat).at_css(".paper-name").text.strip, row.call(seat).at_css(".paper-role").text.strip ] })
          .to eq([ [ "Игрок 1", "" ], [ "Игрок 2", "Ш" ], [ "Игрок 3", "Д" ], [ "Игрок 4", "М" ], [ "Игрок 5", "" ] ])
      end

      it "marks a cell per foul and per technical foul" do
        expect([ row.call(7), row.call(9) ].map { |r| [ r.css(".paper-foul").map(&:text), r.css(".paper-tech").map(&:text) ] })
          .to eq([ [ %w[V V] + [ "", "" ], [ "", "" ] ], [ [ "", "", "", "" ], [ "V", "" ] ] ])
      end

      it "writes the points and the extra points" do
        expect([ row.call(6), row.call(3) ].map { |r| [ r.at_css(".paper-points").text.strip, r.at_css(".paper-plus").text.strip ] })
          .to eq([ [ "1", "0,65" ], [ "0", "" ] ])
      end

      it "crosses out the players who left" do
        expect(page.css(".paper-row--out").map { |r| r["id"] }).to eq(%w[paper-seat-1 paper-seat-5])
      end

      it "writes the will on the row of the player who left" do
        expect(row.call(5).at_css(".paper-will").text.squish).to eq("Ш 2 К 1 6 Ч 3")
      end

      it "fills the winning team, the best move and the judge" do
        expect([ cells.call(".paper-winner"), cells.call(".paper-best-move .paper-value"), cells.call(".paper-judge") ])
          .to eq([ [ "Мирные" ], [ "3", "4", "8", "1" ], [ "Марина" ] ])
      end

      it "leaves the day best move blank" do
        expect(cells.call(".paper-day-best-move .paper-value")).to eq([ "", "", "", "" ])
      end

      it "writes the shots night by night on the twelve cells" do
        expect(cells.call(".paper-shot")).to eq([ "1", "X" ] + Array.new(10, ""))
      end

      it "fills the first voting with the nominees, who nominated them, their votes and who left" do
        voting = page.at_css("#paper-voting-1")
        expect([ voting.css(".paper-nominee").map { |cell| cell.text.squish }, voting.css(".paper-count").map(&:text).first(3),
                 voting.css(".paper-voters").map(&:text).first(2), voting.at_css(".paper-left").text.strip ])
          .to eq([ [ "5 1", "6 2", "", "", "", "", "", "" ], [ "6", "4", "" ], [ "1 2 3 4 7 8", "5 6 9 10" ], "5" ])
      end

      it "draws the six votings with the blank's columns" do
        expect((1..6).map { |number| page.css("#paper-voting-#{number} .paper-nominee").size }).to eq([ 8, 8, 8, 8, 5, 3 ])
      end
    end

    context "when the game ended with a lift opened but not voted" do
      let_it_be(:lift_game) do
        create(:game, result: "mafia_victory").tap do |ended|
          (1..10).each { |seat| create(:game_participation, game: ended, seat:, role_code: "peace") }
          [
            [ "nominate", { actor_seat: 1, target_seats: [ 4 ] } ], [ "nominate", { actor_seat: 2, target_seats: [ 2 ] } ],
            [ "vote", { target_seats: [ 4 ], metadata: { "voters" => [ 1, 2 ] } } ], [ "vote", { target_seats: [ 2 ], metadata: { "voters" => [ 3, 4 ] } } ],
            [ "round_closed", { metadata: { "outcome" => "repeat", "leaders" => [ 4, 2 ] } } ],
            [ "vote", { target_seats: [ 4 ], metadata: { "voters" => [ 1, 2 ] } } ], [ "vote", { target_seats: [ 2 ], metadata: { "voters" => [ 3, 4 ] } } ],
            [ "round_closed", { metadata: { "outcome" => "lift", "leaders" => [ 4, 2 ] } } ],
            [ "game_finished", { metadata: { "result" => "mafia_victory" } } ]
          ].each { |kind, attributes| create(:game_protocol_event, { game: ended, kind:, day_number: 0 }.merge(attributes)) }
        end
      end

      before do
        sign_in judge
        get paper_judge_protocol_path(lift_game)
      end

      it "renders the voting without a lift note" do
        expect([ response.status, page.css("#paper-voting-1 .paper-lift").size, page.css("#paper-voting-1 .paper-revote-seat").map { |c| c.text.strip }.first(2) ])
          .to eq([ 200, 0, %w[4 2] ])
      end
    end

    context "when no game has the slug" do
      before do
        sign_in judge
        get paper_judge_protocol_path("missing")
      end

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when the game is still in progress" do
      let_it_be(:in_progress_game) do
        create(:game, result: "in_progress").tap do |unfinished|
          create(:game_protocol_event, game: unfinished, kind: "game_finished", metadata: { "result" => "peace_victory" })
        end
      end

      before do
        sign_in judge
        get paper_judge_protocol_path(in_progress_game)
      end

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when the game was finished on the protocol form" do
      let_it_be(:paper_game) { create(:game, result: "mafia_victory") }

      before do
        sign_in judge
        get paper_judge_protocol_path(paper_game)
      end

      it { expect(response).to have_http_status(:not_found) }
    end
  end

  describe "the paper protocol link" do
    let_it_be(:form_game) { create(:game, competition: series, result: "mafia_victory") }
    let(:paper_links) { page.css("a[href$='/paper']").pluck("href") }

    before { sign_in judge }

    context "on the protocol list" do
      before { get judge_protocols_path }

      it "is offered only for the games the live protocol finished, in a new tab" do
        expect([ paper_links, page.css("a[href$='/paper']").pluck("target") ]).to eq([ [ paper_judge_protocol_path(game) ], [ "_blank" ] ])
      end
    end

    context "on the protocol form of a game the live protocol finished" do
      before { get edit_judge_protocol_path(game) }

      it { expect(paper_links).to eq([ paper_judge_protocol_path(game) ]) }
    end

    context "on the protocol form of another game" do
      before { get edit_judge_protocol_path(form_game) }

      it { expect(paper_links).to be_empty }
    end

    context "on the live protocol page of a finished game" do
      before do
        create(:feature_toggle, key: "live_protocol", enabled: true)
        get live_judge_protocol_path(game)
      end

      it { expect(paper_links).to eq([ paper_judge_protocol_path(game) ]) }
    end
  end
end
