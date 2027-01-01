require "rails_helper"

# What the admin does today is covered in spec/requests/avo_game_participations_broadcast_spec.rb. The status and the
# best move seats have no field in Avo, so a save that changes only them is covered here.
RSpec.describe BroadcastOverlayParticipationService do
  let_it_be(:game) { create(:game) }

  let(:participation) { create(:game_participation, game:, seat: 3) }
  let(:sent) { [] }

  before do
    participation.update!(changes)
    allow(GameProtocolChannel).to receive(:broadcast_to) { |target, payload| sent << [ target, payload ] }
    described_class.call(participation:)
  end

  context "when the save changed the status" do
    let(:changes) { { status: "voted_out" } }

    it "sends the status only" do
      expect(sent).to eq([ [ game, { scope: "participation", seat: 3, field: "status", value: "voted_out" } ] ])
    end
  end

  context "when the save changed the best move seats" do
    let(:changes) { { best_move_seats: [ 1, 2 ] } }

    it "sends the seats only" do
      expect(sent).to eq([ [ game, { scope: "participation", seat: 3, field: "best_move_seats", value: [ 1, 2 ] } ] ])
    end
  end
end
