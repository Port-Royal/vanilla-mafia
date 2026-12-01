require "rails_helper"

RSpec.describe CompetitionPlaces do
  describe ".call" do
    subject(:places) { described_class.call(players_sorted, participations_by_player) }

    let(:players) { (1..4).map { |id| build_stubbed(:player, id:) } }
    let(:card) { ->(plus, minus = 0) { build_stubbed(:game_participation, plus:, minus:) } }
    let(:players_sorted) { players }
    let(:labels) { places.map(&:label) }

    context "when every total differs" do
      let(:participations_by_player) do
        { players[0] => [ card.(3) ], players[1] => [ card.(2) ], players[2] => [ card.(1) ], players[3] => [ card.(0) ] }
      end

      it { expect(labels).to eq(%w[1 2 3 4]) }
      it { expect(places.map(&:players)).to eq(players.map { |player| [ player ] }) }
      it { expect(places).to all(be_a(described_class::Place)) }
    end

    context "when totals are equal" do
      let(:participations_by_player) do
        {
          players[0] => [ card.(3) ],
          players[1] => [ card.(2), card.(1, 1) ],
          players[2] => [ card.(2) ],
          players[3] => [ card.(1) ]
        }
      end

      it { expect(labels).to eq(%w[1 2/3 4]) }
      it { expect(places.second.players).to eq(players[1..2]) }
    end

    context "when all totals are equal" do
      let(:participations_by_player) { players.index_with { [ card.(1) ] } }

      it { expect(labels).to eq([ "1/2/3/4" ]) }
    end

    context "without players" do
      let(:players_sorted) { [] }
      let(:participations_by_player) { {} }

      it { expect(places).to eq([]) }
    end
  end

  it { expect(described_class::Place.members).to eq(%i[label players]) }
end
