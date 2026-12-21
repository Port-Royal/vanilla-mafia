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

  let_it_be(:filed_at) { Time.zone.parse("2026-11-01 12:00") }

  # Holders whose claim to the player was decided after the dispute was filed took it later, so the dispute was not
  # filed against them.
  let_it_be(:handed_over_dispute) do
    handed_player = create(:player)
    create(:user, player: handed_player)
    create(:player_claim, :dispute, player: handed_player, status: "pending", created_at: filed_at).tap do
      User.find_by!(player: handed_player).update!(player: nil)
      later_holder = create(:user)
      create(:player_claim, user: later_holder, player: handed_player, status: "approved")
        .update_columns(dispute: true, evidence: "Mine.", reviewed_at: filed_at + 1.day)
      later_holder.update!(player: handed_player)
    end
  end
  let_it_be(:auto_approved_dispute) do
    auto_player = create(:player)
    create(:user, player: auto_player)
    create(:player_claim, :dispute, player: auto_player, status: "pending", created_at: filed_at).tap do
      User.find_by!(player: auto_player).update!(player: nil)
      later_holder = create(:user)
      create(:player_claim, user: later_holder, player: auto_player, status: "approved", created_at: filed_at + 1.day)
      later_holder.update!(player: auto_player)
    end
  end
  let_it_be(:claimed_before_dispute) do
    early_player = create(:player)
    early_holder = create(:user)
    create(:player_claim, user: early_holder, player: early_player, status: "approved", created_at: filed_at - 2.days)
      .update_columns(reviewed_at: filed_at - 1.day)
    early_holder.update!(player: early_player)
    create(:player_claim, :dispute, player: early_player, status: "pending", created_at: filed_at)
  end

  def migrate(*directions)
    ActiveRecord::Migration.suppress_messages { directions.each { |direction| migration.migrate(direction) } }
  end

  before do
    PlayerClaim.where(id: [ pending_dispute, rejected_dispute, plain_claim, freed_dispute, handed_over_dispute,
                            auto_approved_dispute, claimed_before_dispute ]).update_all(disputed_user_id: nil)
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

    it "leaves disputes unset when the holder's claim was approved after the dispute was filed" do
      expect(handed_over_dispute.reload.disputed_user_id).to be_nil
    end

    it "leaves disputes unset when the holder's claim was auto-approved after the dispute was filed" do
      expect(auto_approved_dispute.reload.disputed_user_id).to be_nil
    end

    it "records a holder whose claim was approved before the dispute was filed" do
      expect(claimed_before_dispute.reload.disputed_user).to eq(User.find_by!(player_id: claimed_before_dispute.player_id))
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
