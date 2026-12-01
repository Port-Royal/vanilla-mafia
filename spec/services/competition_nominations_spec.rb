require "rails_helper"

RSpec.describe CompetitionNominations do
  describe ".call" do
    subject(:nominations) { described_class.call(games:, participations_by_player:) }

    let(:roles) { %w[peace mafia sheriff don].index_with { |code| build_stubbed(:role, code:) } }
    let(:town_win) { build_stubbed(:game, result: "peace_victory") }
    let(:mafia_win) { build_stubbed(:game, result: "mafia_victory") }
    let(:draw) { build_stubbed(:game, result: "draw") }
    let(:running) { build_stubbed(:game, result: "in_progress") }
    let(:games) { [ town_win, mafia_win, draw, running ] }
    let(:card) do
      lambda do |game, role, plus, minus: 0, best_move: nil|
        build_stubbed(:game_participation, game:, role: role && roles.fetch(role), plus:, minus:, best_move:)
      end
    end
    let(:player) { ->(id) { build_stubbed(:player, id:) } }
    let(:ann) { player.(1) }
    let(:ben) { player.(2) }
    let(:cid) { player.(3) }
    let(:dan) { player.(4) }
    let(:by_title) { nominations.to_h { |nomination| [ nomination.title, nomination ] } }
    let(:winners) { nominations.to_h { |nomination| [ nomination.title, nomination.player ] } }
    let(:points) { nominations.to_h { |nomination| [ nomination.title, nomination.points ] } }

    context "when counting the extra points" do
      let(:participations_by_player) do
        {
          ann => [ card.(town_win, "peace", 1.5), card.(mafia_win, "mafia", 1, minus: 0.2, best_move: 0.3) ],
          ben => [ card.(town_win, "mafia", 0.8), card.(draw, "sheriff", 0.4) ],
          cid => [ card.(running, "don", 5), card.(town_win, "don", 0.1) ],
          dan => [ card.(town_win, nil, 5), build_stubbed(:game_participation, game: town_win, plus: 5) ]
        }
      end

      it { expect(nominations.map(&:title)).to eq(%w[mvp red black sheriff don]) }
      it { expect(nominations).to all(be_a(described_class::Nomination)) }
      it { expect(winners).to eq("mvp" => ben, "red" => ann, "black" => ben, "sheriff" => ben, "don" => cid) }
      it { expect(points).to eq("mvp" => 1.2.to_d, "red" => 0.5.to_d, "black" => 0.8.to_d, "sheriff" => 0.4.to_d, "don" => 0.1.to_d) }
      it { expect(nominations.map(&:role_code)).to eq([ nil, "peace", "mafia", "sheriff", "don" ]) }
    end

    context "when nobody had a card" do
      let(:participations_by_player) { { ann => [ card.(town_win, "peace", 1) ], ben => [ card.(running, "don", 1) ] } }

      it { expect(nominations.map(&:title)).to eq(%w[mvp red]) }
    end

    context "when no game is in progress" do
      let(:games) { [ town_win ] }
      let(:participations_by_player) { { ann => [ card.(town_win, "peace", 1) ] } }

      it { expect(winners).to eq("mvp" => ann, "red" => ann) }
    end

    context "when no game is finished" do
      let(:participations_by_player) { { ann => [ card.(running, "peace", 1) ] } }

      it { expect(nominations).to be_empty }
    end

    context "when MVP extra points are equal" do
      context "with different totals in the table, a running game included" do
        let(:participations_by_player) do
          { ann => [ card.(town_win, "peace", 1.5) ], ben => [ card.(town_win, "mafia", 0.5), card.(running, "peace", 2) ] }
        end

        it { expect(winners["mvp"]).to eq(ben) }
      end

      context "with equal totals and a sheriff card" do
        let(:participations_by_player) { { ann => [ card.(town_win, "peace", 1.5) ], ben => [ card.(town_win, "sheriff", 1.5) ] } }

        it { expect(winners["mvp"]).to eq(ben) }
      end

      context "with equal totals and a don card" do
        let(:participations_by_player) { { ann => [ card.(town_win, "peace", 1.5) ], ben => [ card.(mafia_win, "don", 1.5) ] } }

        it { expect(winners["mvp"]).to eq(ben) }
      end

      context "with nothing else to tell them apart" do
        let(:participations_by_player) { { ben => [ card.(town_win, "peace", 1.5) ], ann => [ card.(town_win, "peace", 1.5) ] } }

        it { expect(by_title["mvp"]).to have_attributes(player: ann, points: 0.5.to_d) }
      end
    end

    context "when role extra points are equal" do
      context "with more points in the role" do
        let(:participations_by_player) do
          { ann => [ card.(mafia_win, "peace", 0.5), card.(draw, "mafia", 3) ], ben => [ card.(town_win, "peace", 1.5) ] }
        end

        it { expect(winners["red"]).to eq(ben) }
      end

      context "with equal points and more games in the role" do
        let(:participations_by_player) do
          {
            ann => [ card.(town_win, "peace", 1.5), card.(draw, "mafia", 3) ],
            ben => [ card.(town_win, "peace", 1.2), card.(mafia_win, "peace", 0.3) ]
          }
        end

        it { expect(winners["red"]).to eq(ben) }
      end

      context "with equal points and games and a higher total in the table" do
        let(:participations_by_player) do
          { ann => [ card.(town_win, "peace", 1.5) ], ben => [ card.(town_win, "peace", 1.5), card.(running, "mafia", 1) ] }
        end

        it { expect(winners["red"]).to eq(ben) }
      end

      context "with nothing else to tell them apart" do
        let(:participations_by_player) { { ben => [ card.(town_win, "peace", 1.5) ], ann => [ card.(town_win, "peace", 1.5) ] } }

        it { expect(winners["red"]).to eq(ann) }
      end
    end
  end

  describe "the definitions" do
    it { expect(described_class::Nomination.members).to eq(%i[title role_code player points]) }
    it { expect([ described_class::ROLE_TITLES, described_class::HARD_ROLES, described_class::WINNING_TEAMS ]).to all(be_frozen) }
    it { expect(described_class.private_instance_methods(false)).to include(:mvp, :role_title, :nomination, :won?) }
  end
end
