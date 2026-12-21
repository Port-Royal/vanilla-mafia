require "rails_helper"

RSpec.describe ReviewClaimService do
  let(:admin) { create(:user, :admin) }

  describe ".approve" do
    let(:claim) { create(:player_claim, status: "pending") }

    it "updates the claim status to approved" do
      described_class.approve(claim: claim, admin: admin)

      expect(claim.reload.status).to eq("approved")
    end

    it "sets the reviewed_by to the admin" do
      described_class.approve(claim: claim, admin: admin)

      expect(claim.reload.reviewed_by).to eq(admin)
    end

    it "sets the reviewed_at timestamp" do
      described_class.approve(claim: claim, admin: admin)

      expect(claim.reload.reviewed_at).to be_present
    end

    it "clears the rejection_reason" do
      claim.update!(rejection_reason: "old reason")
      described_class.approve(claim: claim, admin: admin)

      expect(claim.reload.rejection_reason).to be_nil
    end

    it "assigns the player to the claiming user" do
      described_class.approve(claim: claim, admin: admin)

      expect(claim.user.reload.player_id).to eq(claim.player_id)
    end

    context "when claim is not pending" do
      let(:claim) { create(:player_claim, status: "rejected") }

      it "raises ArgumentError" do
        expect { described_class.approve(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "claim must be pending")
      end
    end

    context "when user is already linked to a different player" do
      let(:other_player) { create(:player) }
      let(:claim) { create(:player_claim, status: "pending") }

      before { claim.user.update!(player: other_player) }

      it "raises ArgumentError" do
        expect { described_class.approve(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "user already linked to a different player")
      end
    end

    context "when the player was claimed by another user after the claim was filed" do
      let(:other_claim) { create(:player_claim, player: claim.player, status: "pending") }

      before do
        other_claim
        described_class.approve(claim: claim, admin: admin)
      end

      it "raises ArgumentError with the translated message" do
        expect { described_class.approve(claim: other_claim, admin: admin) }
          .to raise_error(ArgumentError, I18n.t("player_claims.review.errors.player_already_claimed"))
      end

      it "leaves the claim pending" do
        expect { described_class.approve(claim: other_claim, admin: admin) }.to raise_error(ArgumentError)

        expect(other_claim.reload).to have_attributes(status: "pending", reviewed_by: nil, reviewed_at: nil)
      end

      it "does not link the claimant to the player" do
        expect { described_class.approve(claim: other_claim, admin: admin) }.to raise_error(ArgumentError)

        expect(other_claim.user.reload.player_id).to be_nil
      end

      it "keeps the player with the first claimant" do
        expect { described_class.approve(claim: other_claim, admin: admin) }.to raise_error(ArgumentError)

        expect(claim.player.reload.user).to eq(claim.user)
      end
    end

    # The admin may approve a claim loaded before someone else changed it, its claimant or its player: the locks
    # reload all three, so the checks see the rows as they are now.
    context "when the claim was rejected after it was loaded" do
      before { PlayerClaim.find(claim.id).update!(status: "rejected") }

      it "raises ArgumentError" do
        expect { described_class.approve(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "claim must be pending")
      end
    end

    context "when the claimant was linked to a different player after the claim was loaded" do
      before do
        claim.user
        User.find(claim.user_id).update!(player: create(:player))
      end

      it "raises ArgumentError" do
        expect { described_class.approve(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "user already linked to a different player")
      end
    end

    context "when the player was linked to another user after the claim was loaded" do
      before do
        claim.player.user
        create(:user, player: Player.find(claim.player_id))
      end

      it "raises ArgumentError with the translated message" do
        expect { described_class.approve(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, I18n.t("player_claims.review.errors.player_already_claimed"))
      end
    end

    context "when linking the claimant fails" do
      let(:claimant) { claim.user }

      # claim.lock! reloads the claim and drops its cached user, so the stubbed claimant is handed back explicitly.
      before do
        allow(claim).to receive(:user).and_return(claimant)
        allow(claimant).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)
      end

      it "rolls the claim back to pending" do
        expect { described_class.approve(claim: claim, admin: admin) }.to raise_error(ActiveRecord::RecordInvalid)

        expect(claim.reload.status).to eq("pending")
      end
    end

    context "when the claimant is already linked to the claimed player" do
      before { claim.user.update!(player: claim.player) }

      it "approves the claim" do
        described_class.approve(claim: claim, admin: admin)

        expect(claim.reload.status).to eq("approved")
      end
    end
  end

  describe ".approve_dispute" do
    let(:player) { create(:player) }
    let(:owner) { create(:user) }
    let(:owner_claim) { create(:player_claim, user: owner, player: player, status: "approved", dispute: false) }
    let(:disputant) { create(:user) }
    let(:claim) { create(:player_claim, :dispute, user: disputant, player: player, status: "pending") }

    before do
      owner_claim
      owner.update!(player: player)
    end

    it "updates the claim status to approved" do
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(claim.reload.status).to eq("approved")
    end

    it "sets the reviewed_by to the admin" do
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(claim.reload.reviewed_by).to eq(admin)
    end

    it "sets the reviewed_at timestamp" do
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(claim.reload.reviewed_at).to be_present
    end

    it "clears the rejection_reason" do
      claim.update!(rejection_reason: "old reason")
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(claim.reload.rejection_reason).to be_nil
    end

    it "assigns the player to the disputant user" do
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(disputant.reload.player_id).to eq(player.id)
    end

    it "unlinks the current owner from the player" do
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(owner.reload.player_id).to be_nil
    end

    it "rejects the original owner's approved claim" do
      described_class.approve_dispute(claim: claim, admin: admin)

      expect(owner_claim.reload).to have_attributes(
        status: "rejected",
        rejection_reason: "Superseded by approved dispute",
        reviewed_by: admin,
        reviewed_at: be_present
      )
    end

    context "when other approved claims name the owner or the player" do
      # Rows left approved by data from before the dispute flow: only the owner's claim for this player is superseded.
      let!(:earlier_claim) do
        create(:player_claim, player: create(:player), status: "approved").tap { |c| c.update_columns(player_id: player.id) }
      end
      let!(:owner_other_claim) do
        create(:player_claim, player: create(:player), status: "approved").tap { |c| c.update_columns(user_id: owner.id) }
      end

      before do
        PlayerClaim.where(id: owner_claim.id).update_all(id: PlayerClaim.maximum(:id) + 1)
        described_class.approve_dispute(claim: claim, admin: admin)
      end

      it "leaves the other claims approved" do
        expect([ earlier_claim.reload.status, owner_other_claim.reload.status ]).to eq(%w[approved approved])
      end
    end

    context "when the player's id differs from the owner's" do
      let(:player) { create(:player, id: 10_000) }

      it "rejects the original owner's approved claim" do
        described_class.approve_dispute(claim: claim, admin: admin)

        expect(owner_claim.reload.status).to eq("rejected")
      end
    end

    context "when the disputant holds the player now" do
      before do
        claim
        owner.update!(player: nil)
        disputant.update!(player: player)
      end

      it "raises ArgumentError with the translated message" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, I18n.t("player_claims.review.errors.holder_changed"))
      end
    end

    context "when the owner's claim for the player was rejected before" do
      before do
        owner_claim.update_columns(status: "rejected", rejection_reason: "Old reason")
        described_class.approve_dispute(claim: claim, admin: admin)
      end

      it "keeps its rejection reason" do
        expect(owner_claim.reload.rejection_reason).to eq("Old reason")
      end
    end

    context "when the owner was linked without a claim" do
      before do
        owner_claim.destroy!
        described_class.approve_dispute(claim: claim, admin: admin)
      end

      it "moves the player to the disputant" do
        expect([ disputant.reload.player_id, owner.reload.player_id ]).to eq([ player.id, nil ])
      end
    end

    # The admin may approve a dispute loaded before someone else changed it or its disputant: the locks reload them.
    context "when the dispute was rejected after it was loaded" do
      before do
        claim
        PlayerClaim.find(claim.id).update!(status: "rejected")
      end

      it "raises ArgumentError" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "claim must be a pending dispute")
      end
    end

    context "when the disputant was linked to a different player after the dispute was loaded" do
      before do
        claim.user
        User.find(disputant.id).update!(player: create(:player))
      end

      it "raises ArgumentError" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "user already linked to a different player")
      end
    end

    context "when linking the disputant fails" do
      let(:failing_disputant) { claim.user }

      # claim.lock! reloads the claim and drops its cached user, so the stubbed disputant is handed back explicitly.
      before do
        allow(claim).to receive(:user).and_return(failing_disputant)
        allow(failing_disputant).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)
      end

      it "rolls the dispute back to pending" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ActiveRecord::RecordInvalid)

        expect(claim.reload.status).to eq("pending")
      end

      it "leaves the owner linked" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ActiveRecord::RecordInvalid)

        expect(owner.reload.player_id).to eq(player.id)
      end
    end

    context "when approving the dispute fails" do
      before do
        claim
        allow(claim).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)
      end

      it "raises the error" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context "when unlinking the owner fails" do
      before do
        claim
        allow(User).to receive(:find_by).and_call_original
        allow(User).to receive(:find_by).with(player_id: player.id).and_return(owner)
        allow(owner).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)
      end

      it "raises the error" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context "when disputant is already linked to a different player" do
      let(:other_player) { create(:player) }

      before do
        claim # force claim creation before linking disputant
        disputant.update!(player: other_player)
      end

      it "raises ArgumentError" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "user already linked to a different player")
      end
    end

    context "when claim is not pending" do
      let(:claim) { create(:player_claim, :dispute, user: disputant, player: player, status: "rejected") }

      it "raises ArgumentError" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "claim must be a pending dispute")
      end
    end

    context "when claim is not a dispute" do
      let(:claim) { create(:player_claim, user: disputant, status: "pending", dispute: false) }

      it "raises ArgumentError" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, "claim must be a pending dispute")
      end
    end

    context "when the owner holds the player through an approved dispute" do
      # A dispute can only be filed for a held player, so the earlier holder is skipped by turning a claim into one.
      let(:owner_claim) do
        create(:player_claim, user: owner, player: player, status: "approved").tap do |owner_dispute|
          owner_dispute.update_columns(dispute: true, evidence: "This is my profile.")
        end
      end

      it "rejects the owner's approved dispute" do
        described_class.approve_dispute(claim: claim, admin: admin)

        expect(owner_claim.reload).to have_attributes(status: "rejected", rejection_reason: "Superseded by approved dispute")
      end
    end

    context "when another dispute against the same owner was approved first" do
      let(:first_disputant) { create(:user) }
      let(:first_claim) { create(:player_claim, :dispute, user: first_disputant, player: player, status: "pending") }

      before do
        claim
        described_class.approve_dispute(claim: first_claim, admin: admin)
      end

      it "raises ArgumentError with the translated message" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, I18n.t("player_claims.review.errors.holder_changed"))
      end

      it "leaves the dispute pending" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ArgumentError)

        expect(claim.reload).to have_attributes(status: "pending", reviewed_by: nil, reviewed_at: nil)
      end

      it "keeps the player with the first disputant" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ArgumentError)

        expect([ first_disputant.reload.player_id, disputant.reload.player_id ]).to eq([ player.id, nil ])
      end

      it "keeps the first dispute approved" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ArgumentError)

        expect(first_claim.reload.status).to eq("approved")
      end
    end

    context "when the player changed hands after the dispute was filed" do
      let(:new_holder) { create(:user) }

      # The claim is loaded before the handover, as an admin's open page would be: the lock must see the new holder.
      before do
        claim.player.user
        owner.update!(player: nil)
        new_holder.update!(player: player)
      end

      it "raises ArgumentError with the translated message" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, I18n.t("player_claims.review.errors.holder_changed"))
      end

      it "keeps the player with the new holder" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }.to raise_error(ArgumentError)

        expect(new_holder.reload.player_id).to eq(player.id)
      end
    end

    context "when the dispute recorded no holder and the player is held" do
      before { claim.update_columns(disputed_user_id: nil) }

      it "raises ArgumentError with the translated message" do
        expect { described_class.approve_dispute(claim: claim, admin: admin) }
          .to raise_error(ArgumentError, I18n.t("player_claims.review.errors.holder_changed"))
      end
    end

    context "when the holder let the player go after the dispute was filed" do
      before do
        claim
        owner.update!(player: nil)
      end

      it "gives the free player to the disputant" do
        described_class.approve_dispute(claim: claim, admin: admin)

        expect(disputant.reload.player_id).to eq(player.id)
      end

      it "approves the dispute" do
        described_class.approve_dispute(claim: claim, admin: admin)

        expect(claim.reload.status).to eq("approved")
      end
    end

    context "when the holder deleted their account after the dispute was filed" do
      before do
        claim
        owner.destroy!
      end

      it "gives the free player to the disputant" do
        described_class.approve_dispute(claim: claim, admin: admin)

        expect(disputant.reload.player_id).to eq(player.id)
      end
    end
  end

  describe ".reject" do
    let(:claim) { create(:player_claim, status: "pending") }
    let(:reason) { "Недостаточно доказательств" }

    it "updates the claim status to rejected" do
      described_class.reject(claim: claim, admin: admin, reason: reason)

      expect(claim.reload.status).to eq("rejected")
    end

    it "sets the reviewed_by to the admin" do
      described_class.reject(claim: claim, admin: admin, reason: reason)

      expect(claim.reload.reviewed_by).to eq(admin)
    end

    it "sets the reviewed_at timestamp" do
      described_class.reject(claim: claim, admin: admin, reason: reason)

      expect(claim.reload.reviewed_at).to be_present
    end

    it "stores the rejection reason" do
      described_class.reject(claim: claim, admin: admin, reason: reason)

      expect(claim.reload.rejection_reason).to eq(reason)
    end

    it "does not assign the player to the user" do
      described_class.reject(claim: claim, admin: admin, reason: reason)

      expect(claim.user.reload.player_id).to be_nil
    end

    context "when claim is not pending" do
      let(:claim) { create(:player_claim, status: "approved") }

      it "raises ArgumentError" do
        expect { described_class.reject(claim: claim, admin: admin, reason: reason) }
          .to raise_error(ArgumentError, "claim must be pending")
      end
    end
  end
end
