require "rails_helper"

RSpec.describe GameProtocolTombstone do
  describe "associations" do
    it { is_expected.to belong_to(:game) }
  end

  describe "validations" do
    subject { create(:game_protocol_tombstone) }

    it { is_expected.to validate_presence_of(:client_id) }
    it { is_expected.to validate_presence_of(:action_id) }
    it { is_expected.to validate_presence_of(:deleted_at) }
    it { is_expected.to validate_uniqueness_of(:client_id).scoped_to(:game_id) }
  end

  describe "game association" do
    let!(:tombstone) { create(:game_protocol_tombstone) }

    it "is deleted with the game" do
      expect { tombstone.game.destroy! }.to change(described_class, :count).by(-1)
    end
  end
end
