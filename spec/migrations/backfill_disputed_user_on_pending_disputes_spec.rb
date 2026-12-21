# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261221100100_backfill_disputed_user_on_pending_disputes"

RSpec.describe BackfillDisputedUserOnPendingDisputes do
  let(:migration) { described_class.new }

  let_it_be(:player) { create(:player) }
  let_it_be(:holder) { create(:user, player: player) }
  let_it_be(:free_player) { create(:player) }
  let_it_be(:earlier_holder) { create(:user) }

  let_it_be(:pending_dispute) { create(:player_claim, :dispute, player: player, status: "pending") }
  let_it_be(:rejected_dispute) { create(:player_claim, :dispute, player: player, status: "rejected") }
  let_it_be(:recorded_dispute) { create(:player_claim, :dispute, player: player, status: "pending") }
  let_it_be(:plain_claim) { create(:player_claim, player: free_player, status: "pending") }

  # Disputes filed against a holder who has since let the player go: the player is free now.
  let_it_be(:freed_dispute) do
    create(:user, player: free_player)
    create(:player_claim, :dispute, player: free_player, status: "pending").tap { User.find_by!(player: free_player).update!(player: nil) }
  end

  def migrate(*directions)
    ActiveRecord::Migration.suppress_messages { directions.each { |direction| migration.migrate(direction) } }
  end

  before do
    PlayerClaim.where(id: [ pending_dispute, rejected_dispute, plain_claim, freed_dispute ]).update_all(disputed_user_id: nil)
    recorded_dispute.update_columns(disputed_user_id: earlier_holder.id)
  end

  describe "#up" do
    before { migrate(:up) }

    it "records the player's holder on pending disputes" do
      expect(pending_dispute.reload.disputed_user).to eq(holder)
    end

    it "leaves decided disputes unset" do
      expect(rejected_dispute.reload.disputed_user_id).to be_nil
    end

    it "leaves plain claims unset" do
      expect(plain_claim.reload.disputed_user_id).to be_nil
    end

    it "leaves disputes for a free player unset" do
      expect(freed_dispute.reload.disputed_user_id).to be_nil
    end

    it "keeps a holder already recorded" do
      expect(recorded_dispute.reload.disputed_user).to eq(earlier_holder)
    end
  end

  describe "#down" do
    before { migrate(:up, :down) }

    it "leaves the recorded holders alone" do
      expect(pending_dispute.reload.disputed_user).to eq(holder)
    end
  end
end
