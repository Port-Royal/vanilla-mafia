require "rails_helper"

# What is sent, and when, is covered in spec/requests/overlay_renames_broadcast_spec.rb.
RSpec.describe BroadcastOverlayPlayerService do
  let_it_be(:player) { create(:player, name: "Алиса") }

  let(:game) { create(:game) }
  let(:participation) { create(:game_participation, game:, player:, seat:) }
  let(:seat) { 3 }

  before do
    participation
    allow(GameProtocolChannel).to receive(:broadcast_to)
    allow(Sentry).to receive(:capture_exception)
  end

  context "when the player has no seat" do
    let(:seat) { nil }

    before { described_class.call(player:) }

    it "sends nothing" do
      expect(GameProtocolChannel).not_to have_received(:broadcast_to)
    end

    it "reports no error" do
      expect(Sentry).not_to have_received(:capture_exception)
    end
  end

  context "when a judge gives the seat to another player meanwhile" do
    let(:other) { create(:player, name: "Борис") }

    before do
      allow_any_instance_of(Game).to receive(:with_stored_state).and_wrap_original do |call, &block|
        participation.update!(player: other)
        call.call(&block)
      end
      described_class.call(player:)
    end

    it "sends nothing" do
      expect(GameProtocolChannel).not_to have_received(:broadcast_to)
    end
  end
end
