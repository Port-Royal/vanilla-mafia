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
        rejection_reason: "Superseded by approved dispute"
      )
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
