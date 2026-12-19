require "rails_helper"

RSpec.describe PaperProtocol do
  subject(:paper) { described_class.new(game) }

  let_it_be(:season) { create(:competition, :season, name: "Сезон 6") }
  let_it_be(:series) { create(:competition, :series, name: "3", parent: season) }
  let_it_be(:roles) { %w[peace sheriff mafia don].map { |code| Role.find_or_create_by!(code:) { |role| role.name = code } } }
  let_it_be(:game) do
    create(:game, competition: series, game_number: 2, table_number: 1, played_on: Date.new(2025, 12, 17), judge: "Марина", result: "peace_victory")
  end
  let_it_be(:seat_roles) { { 2 => "sheriff", 3 => "don", 4 => "mafia", 8 => "mafia" } }
  let_it_be(:participations) do
    (1..10).map do |seat|
      create(:game_participation, game:, seat:, player: create(:player, name: "Игрок #{seat}"), role_code: seat_roles.fetch(seat, "peace"),
                                  plus: seat == 6 ? 0.4 : 0, minus: seat == 7 ? 0.5 : 0, notes: seat == 9 ? "опоздал" : nil)
    end
  end

  let(:record) do
    lambda do |kind, day: 0, phase: "day", actor: nil, targets: [], metadata: {}, text: nil|
      create(:game_protocol_event, game:, kind:, day_number: day, phase:, actor_seat: actor, target_seats: targets, metadata:, text:)
    end
  end

  describe ".available?" do
    let_it_be(:live_game) { create(:game, result: "mafia_victory") }

    context "when the live protocol finished the game" do
      before { create(:game_protocol_event, game: live_game, kind: "game_finished", metadata: { "result" => "mafia_victory" }) }

      it { expect(described_class.available?(live_game)).to be(true) }
    end

    context "when the game was finished on the paper form" do
      before { create(:game_protocol_event, game: live_game, kind: "note", text: "речь") }

      it { expect(described_class.available?(live_game)).to be(false) }
    end

    context "when the game is still in progress" do
      before do
        live_game.update!(result: "in_progress")
        create(:game_protocol_event, game: live_game, kind: "game_finished", metadata: { "result" => "mafia_victory" })
      end

      it { expect(described_class.available?(live_game)).to be(false) }
    end
  end

  describe ".available_ids" do
    let_it_be(:live_games) { create_list(:game, 3, result: "peace_victory") }

    before do
      live_games.first(2).each { |live_game| create(:game_protocol_event, game: live_game, kind: "game_finished", metadata: { "result" => "peace_victory" }) }
      live_games.second.update!(result: "in_progress")
      create(:game_protocol_event, game: live_games.third, kind: "note", text: "речь")
    end

    it "picks the finished games the live protocol finished" do
      expect(described_class.available_ids(live_games.map(&:reload))).to eq(Set[live_games.first.id])
    end

    it "takes a list without games in progress as it is" do
      expect(described_class.available_ids([ live_games.first, live_games.third ].map(&:reload))).to eq(Set[live_games.first.id])
    end
  end

  describe "#header" do
    it "names the root competition as the tournament and the game's own as the stage" do
      expect(paper.header).to have_attributes(tournament: "Сезон 6", stage: "3", played_on: Date.new(2025, 12, 17), table_number: 1,
                                              game_number: 2, judge: "Марина")
    end

    context "when the game belongs to a root competition" do
      let_it_be(:root_game) { create(:game, competition: season, table_number: nil) }

      it "leaves the stage and the unrecorded table blank" do
        expect(described_class.new(root_game).header).to have_attributes(tournament: "Сезон 6", stage: nil, table_number: nil)
      end
    end
  end

  describe "#rows" do
    let(:row) { ->(seat) { paper.rows.fetch(seat - 1) } }

    it "has a row per seat, in seat order" do
      expect(paper.rows.map(&:seat)).to eq((1..10).to_a)
    end

    it "fills the name, role, extra points and notes from the protocol" do
      expect([ row.call(2), row.call(6), row.call(7), row.call(9) ].map { |r| r.to_h.slice(:name, :role_code, :plus, :minus, :notes) }).to eq([
        { name: "Игрок 2", role_code: "sheriff", plus: 0, minus: 0, notes: nil },
        { name: "Игрок 6", role_code: "peace", plus: 0.4, minus: 0, notes: nil },
        { name: "Игрок 7", role_code: "peace", plus: 0, minus: 0.5, notes: nil },
        { name: "Игрок 9", role_code: "peace", plus: 0, minus: 0, notes: "опоздал" }
      ])
    end

    it "gives a point to the winners and none to the losers" do
      expect(paper.rows.map(&:points)).to eq([ 1, 1, 0, 0, 1, 1, 1, 0, 1, 1 ])
    end

    context "with a draw" do
      before { game.update!(result: "draw") }

      it "gives nobody a point" do
        expect(paper.rows.map(&:points).uniq).to eq([ 0 ])
      end
    end

    context "with an empty seat and a seat without a role" do
      before do
        participations[4].destroy!
        participations[5].update!(role_code: nil)
      end

      it "leaves the empty seat's row blank and the roleless player without points" do
        expect([ row.call(5).to_h, row.call(6).points ]).to eq([ PaperProtocol::Row.members.index_with(nil).merge(seat: 5), nil ])
      end
    end

    context "with best move points" do
      before do
        participations[5].update!(best_move: 0.25)
        participations[0].update!(plus: nil, best_move: 0.5)
      end

      it "adds them to the extra points, which the blank has no column for" do
        expect([ row.call(6).plus, row.call(1).plus, row.call(2).plus ]).to eq([ 0.65, 0.5, 0 ])
      end
    end

    context "with fouls and technical fouls, some cancelled" do
      before do
        record.call("foul", targets: [ 3 ])
        record.call("foul", targets: [ 3 ])
        record.call("tech", targets: [ 3 ])
        record.call("foul", targets: [ 6 ])
        record.call("sanction_cancelled", targets: [ 6 ], metadata: { "sanction" => "foul" })
      end

      it "counts what stands" do
        expect([ row.call(3), row.call(6), row.call(1) ].map { |r| [ r.fouls, r.tech ] }).to eq([ [ 2, 1 ], [ 0, 0 ], [ 0, 0 ] ])
      end
    end

    context "with players who left" do
      before do
        record.call("player_left", targets: [ 1 ], phase: "night", metadata: { "reason" => "killed" })
        record.call("player_left", targets: [ 4 ], metadata: { "reason" => "voted" })
        record.call("player_left", targets: [ 8 ], metadata: { "reason" => "removed", "sanction" => "foul" })
        record.call("player_left", targets: [ 7 ], metadata: { "reason" => "removed", "sanction" => "tech" })
        record.call("player_left", targets: [ 5 ], metadata: { "reason" => "removed" })
        record.call("player_left", targets: [ 9 ], metadata: { "reason" => "removed", "sanction" => "foul" })
        record.call("player_restored", targets: [ 9 ])
      end

      it "forgets the sanction of a player restored to the game" do
        expect(row.call(9).to_h.slice(:out, :removed_by)).to eq(out: false, removed_by: nil)
      end

      it "crosses out whoever is still out" do
        expect(paper.rows.select(&:out).map(&:seat)).to eq([ 1, 4, 5, 7, 8 ])
      end

      it "says what removed each removed player" do
        expect(paper.rows.map(&:removed_by)).to eq([ nil, nil, nil, nil, "removed", nil, "tech", "foul", nil, nil ])
      end
    end

    context "with events saved out of their journal order" do
      before do
        create(:game_protocol_event, game:, kind: "player_restored", target_seats: [ 3 ], position: 101)
        create(:game_protocol_event, game:, kind: "player_left", target_seats: [ 3 ], metadata: { "reason" => "removed" }, position: 100)
      end

      it "replays them by their position" do
        expect(row.call(3).out).to be(false)
      end
    end

    context "with wills" do
      before do
        record.call("will", actor: 5, metadata: { "sheriff" => 2, "wheel" => 7, "red" => [ 1, 6 ], "black" => [ 3 ] }, text: "смотрите на 4")
        record.call("will", actor: 1, text: "234к")
        record.call("nominate", day: 1, actor: 5, targets: [ 3 ])
      end

      it "writes each will on the row of the player who left" do
        expect([ row.call(5).will, row.call(1).will, row.call(2).will ]).to eq([
          PaperProtocol::Will.new(sheriff: 2, wheel: 7, red: [ 1, 6 ], black: [ 3 ], text: "смотрите на 4"),
          PaperProtocol::Will.new(sheriff: nil, wheel: nil, red: [], black: [], text: "234к"),
          nil
        ])
      end
    end
  end

  describe "#winner" do
    it { expect(paper.winner).to eq("peace_victory") }
  end

  describe "best moves" do
    before do
      record.call("nominate", actor: 2, targets: [ 5 ])
      record.call("best_move", actor: 5, targets: [ 3, 4, 8 ])
      record.call("shot", phase: "night", targets: [ 1 ])
      record.call("best_move", day: 1, actor: 1, targets: [ 4, 8, 10 ], metadata: { "no_points" => true })
      record.call("nominate", day: 1, actor: 6, targets: [ 7 ])
    end

    it "puts the first night victim's best move in the best move line" do
      expect(paper.best_move).to eq(PaperProtocol::BestMove.new(seat: 1, seats: [ 4, 8, 10 ]))
    end

    it "puts the zero day best move in the day best move line" do
      expect(paper.day_best_move).to eq(PaperProtocol::BestMove.new(seat: 5, seats: [ 3, 4, 8 ]))
    end

    context "with only the zero day best move" do
      before { game.game_protocol_events.where(kind: "best_move", day_number: 1).delete_all }

      it "leaves the best move line blank" do
        expect([ paper.best_move, paper.day_best_move ]).to eq([ nil, PaperProtocol::BestMove.new(seat: 5, seats: [ 3, 4, 8 ]) ])
      end
    end

    context "with only the first night victim's best move" do
      before { game.game_protocol_events.where(kind: "best_move", day_number: 0).delete_all }

      it "leaves the day best move line blank" do
        expect([ paper.best_move, paper.day_best_move ]).to eq([ PaperProtocol::BestMove.new(seat: 1, seats: [ 4, 8, 10 ]), nil ])
      end
    end

    context "when the player named nobody" do
      before { game.game_protocol_events.where(kind: "best_move").find_each { |event| event.update!(target_seats: []) } }

      it "leaves both lines blank" do
        expect([ paper.best_move, paper.day_best_move ]).to eq([ nil, nil ])
      end
    end
  end

  describe "#shots" do
    it "has a cell for every shot of the blank" do
      expect(paper.shots).to eq(Array.new(12))
    end

    context "with shots and misses" do
      before do
        record.call("shot", phase: "night", targets: [ 1 ])
        record.call("miss_shot", phase: "night", day: 1, actor: 3, metadata: { "miss" => "different" })
        record.call("shot", phase: "night", day: 2, targets: [ 7 ])
      end

      it "writes the shot seat or a miss for each night in order" do
        expect(paper.shots.first(4)).to eq([ 1, :miss, 7, nil ])
      end
    end

    context "with shots past the twelfth night" do
      before do
        record.call("shot", phase: "night", day: 11, targets: [ 4 ])
        record.call("shot", phase: "night", day: 12, targets: [ 6 ])
      end

      it "fills the last cell and keeps to the blank" do
        expect(paper.shots).to eq(Array.new(11) + [ 4 ])
      end
    end
  end

  describe "#votings" do
    let(:voting) { ->(number) { paper.votings.fetch(number - 1) } }
    let(:candidate) { PaperProtocol::Candidate }

    it "has a block for every voting of the blank, blank without a vote" do
      expect(paper.votings).to eq(Array.new(6))
    end

    context "with a decided main round" do
      before do
        record.call("nominate", actor: 1, targets: [ 5 ])
        record.call("nominate", actor: 2, targets: [ 6 ])
        record.call("nominate", actor: 7, targets: [ 9 ])
        record.call("nomination_cancelled", actor: 7, targets: [ 9 ])
        record.call("speaker")
        record.call("vote", targets: [ 5 ], metadata: { "voters" => [ 1, 2, 3, 4, 7, 8 ], "auto" => [] })
        record.call("vote", targets: [ 6 ], metadata: { "voters" => [ 5, 6, 9, 10 ], "auto" => [ 5, 6, 9, 10 ] })
        record.call("round_closed", targets: [ 5 ], metadata: { "outcome" => "leave", "leaders" => [ 5 ] })
        record.call("player_left", targets: [ 5 ], metadata: { "reason" => "voted" })
        record.call("player_left", targets: [ 7 ], metadata: { "reason" => "removed" })
        record.call("player_left", phase: "night", targets: [ 9 ], metadata: { "reason" => "killed" })
        record.call("speaker", day: 1, actor: 2)
        record.call("foul", day: 1, targets: [ 3 ])
        record.call("player_left", day: 1, targets: [ 3 ], metadata: { "reason" => "removed" })
      end

      it "lists the standing nominees with who nominated them and who voted for each" do
        expect(voting.call(1).candidates).to eq([
          candidate.new(seat: 5, nominated_by: 1, voters: [ 1, 2, 3, 4, 7, 8 ]),
          candidate.new(seat: 6, nominated_by: 2, voters: [ 5, 6, 9, 10 ])
        ])
      end

      it "names who left by the vote, without a revote or a lift" do
        expect(voting.call(1).to_h.slice(:number, :revote, :lift_voters, :left)).to eq(number: 1, revote: [], lift_voters: nil, left: [ 5 ])
      end

      it "leaves the days without a vote blank" do
        expect(paper.votings.drop(1)).to eq(Array.new(5))
      end
    end

    context "with a lift that never came to a vote" do
      before do
        record.call("nominate", day: 1, actor: 2, targets: [ 4 ])
        record.call("nominate", day: 1, actor: 3, targets: [ 2 ])
        %w[repeat lift].each do |outcome|
          record.call("vote", day: 1, targets: [ 4 ], metadata: { "voters" => [ 2, 6 ] })
          record.call("vote", day: 1, targets: [ 2 ], metadata: { "voters" => [ 3, 4 ] })
          record.call("round_closed", day: 1, metadata: { "outcome" => outcome, "leaders" => [ 4, 2 ] })
        end
      end

      context "when a removal cancelled it" do
        before do
          record.call("player_left", day: 1, targets: [ 9 ], metadata: { "reason" => "removed" })
          record.call("round_cancelled", day: 1)
        end

        it "keeps the revote, notes no lift and marks that nobody left" do
          expect(voting.call(2).to_h.slice(:revote, :lift_voters, :left)).to eq(
            revote: [ candidate.new(seat: 4, nominated_by: nil, voters: [ 2, 6 ]), candidate.new(seat: 2, nominated_by: nil, voters: [ 3, 4 ]) ],
            lift_voters: nil, left: []
          )
        end
      end

      context "when the game finished before it" do
        before { record.call("game_finished", day: 1, metadata: { "result" => "peace_victory" }) }

        it "notes no lift and leaves who left blank" do
          expect(voting.call(2).to_h.slice(:lift_voters, :left)).to eq(lift_voters: nil, left: nil)
        end
      end
    end

    context "with a tie, a revote and a lift" do
      before do
        record.call("nominate", day: 2, actor: 2, targets: [ 4 ])
        record.call("nominate", day: 2, actor: 3, targets: [ 2 ])
        record.call("vote", day: 2, targets: [ 4 ], metadata: { "voters" => [ 2, 6 ], "auto" => [] })
        record.call("vote", day: 2, targets: [ 2 ], metadata: { "voters" => [ 3, 4 ], "auto" => [ 3, 4 ] })
        record.call("round_closed", day: 2, targets: [ 4, 2 ], metadata: { "outcome" => "repeat", "leaders" => [ 4, 2 ] })
        record.call("vote", day: 2, targets: [ 4 ], metadata: { "voters" => [ 2, 6 ], "auto" => [] })
        record.call("vote", day: 2, targets: [ 2 ], metadata: { "voters" => [ 3, 4 ], "auto" => [ 3, 4 ] })
        record.call("round_closed", day: 2, targets: [ 4, 2 ], metadata: { "outcome" => "lift", "leaders" => [ 4, 2 ] })
        record.call("vote", day: 2, targets: [ 4, 2 ], metadata: { "voters" => [ 2, 3, 6 ], "auto" => [], "lift" => true })
        record.call("round_closed", day: 2, targets: [ 4, 2 ], metadata: { "outcome" => "leave", "leaders" => [ 4, 2 ] })
        record.call("player_left", day: 2, targets: [ 4 ], metadata: { "reason" => "voted" })
        record.call("player_left", day: 2, targets: [ 2 ], metadata: { "reason" => "voted" })
      end

      it "fills the third voting with the main round, the revote, the lift and both who left" do
        expect(voting.call(3)).to eq(PaperProtocol::Voting.new(
          number: 3,
          candidates: [ candidate.new(seat: 4, nominated_by: 2, voters: [ 2, 6 ]), candidate.new(seat: 2, nominated_by: 3, voters: [ 3, 4 ]) ],
          revote: [ candidate.new(seat: 4, nominated_by: nil, voters: [ 2, 6 ]), candidate.new(seat: 2, nominated_by: nil, voters: [ 3, 4 ]) ],
          lift_voters: [ 2, 3, 6 ],
          left: [ 4, 2 ]
        ))
      end
    end

    context "with two revotes" do
      before do
        record.call("nominate", day: 1, actor: 1, targets: [ 4 ])
        record.call("nominate", day: 1, actor: 2, targets: [ 6 ])
        record.call("nominate", day: 1, actor: 3, targets: [ 8 ])
        record.call("vote", day: 1, targets: [ 4 ], metadata: { "voters" => [ 1, 2, 3 ] })
        record.call("vote", day: 1, targets: [ 6 ], metadata: { "voters" => [ 4, 5, 6 ] })
        record.call("vote", day: 1, targets: [ 8 ], metadata: { "voters" => [ 7, 8, 9 ] })
        record.call("round_closed", day: 1, metadata: { "outcome" => "repeat", "leaders" => [ 4, 6, 8 ] })
        record.call("vote", day: 1, targets: [ 4 ], metadata: { "voters" => [ 1, 2, 3, 10 ] })
        record.call("vote", day: 1, targets: [ 6 ], metadata: { "voters" => [ 4, 5, 6, 7 ] })
        record.call("vote", day: 1, targets: [ 8 ], metadata: { "voters" => [ 8, 9 ] })
        record.call("round_closed", day: 1, metadata: { "outcome" => "repeat", "leaders" => [ 4, 6 ] })
        record.call("vote", day: 1, targets: [ 4 ], metadata: { "voters" => [ 1, 2, 3, 8, 9 ] })
        record.call("vote", day: 1, targets: [ 6 ], metadata: { "voters" => [ 4, 5, 6, 7, 10 ] })
        record.call("round_closed", day: 1, metadata: { "outcome" => "none", "leaders" => [ 4, 6 ], "reason" => "over_half" })
      end

      it "keeps the last revote, the one that decided, and marks that nobody left" do
        expect(voting.call(2).to_h.slice(:revote, :left)).to eq(
          revote: [ candidate.new(seat: 4, nominated_by: nil, voters: [ 1, 2, 3, 8, 9 ]), candidate.new(seat: 6, nominated_by: nil, voters: [ 4, 5, 6, 7, 10 ]) ],
          left: []
        )
      end
    end

    context "with a skipped vote" do
      before do
        record.call("nominate", actor: 1, targets: [ 5 ])
        record.call("vote_skipped", metadata: { "reason" => "single_candidate_zero" })
      end

      it "lists the nominee without votes and marks that nobody left" do
        expect(voting.call(1)).to have_attributes(candidates: [ candidate.new(seat: 5, nominated_by: 1, voters: nil) ], left: [])
      end
    end

    context "with nobody nominated" do
      before do
        record.call("speaker", day: 1, actor: 2)
        record.call("vote_skipped", day: 1, metadata: { "reason" => "no_candidates" })
      end

      it "opens an empty block that marks that nobody left" do
        expect(voting.call(2)).to eq(PaperProtocol::Voting.new(number: 2, candidates: [], revote: [], lift_voters: nil, left: []))
      end
    end

    context "with a vote cancelled by a removal" do
      before do
        record.call("nominate", day: 1, actor: 1, targets: [ 5 ])
        record.call("nominate", day: 1, actor: 2, targets: [ 6 ])
        record.call("vote", day: 1, targets: [ 5 ], metadata: { "voters" => [ 1 ] })
        record.call("player_left", day: 1, targets: [ 9 ], metadata: { "reason" => "removed" })
        record.call("round_cancelled", day: 1)
      end

      it "keeps the votes given and marks that nobody left" do
        expect(voting.call(2)).to have_attributes(
          candidates: [ candidate.new(seat: 5, nominated_by: 1, voters: [ 1 ]), candidate.new(seat: 6, nominated_by: 2, voters: nil) ], left: []
        )
      end
    end

    context "when the game ends before the day's vote is decided" do
      before do
        record.call("nominate", day: 1, actor: 1, targets: [ 5 ])
        record.call("player_left", day: 1, targets: [ 9 ], metadata: { "reason" => "removed" })
      end

      it "leaves who left blank" do
        expect(voting.call(2).left).to be_nil
      end
    end

    context "with votes after the sixth day" do
      before { record.call("nominate", day: 6, actor: 1, targets: [ 5 ]) }

      it "keeps to the blocks of the blank" do
        expect(paper.votings).to eq(Array.new(6))
      end
    end
  end
end
