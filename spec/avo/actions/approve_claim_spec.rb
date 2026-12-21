# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Actions::ApproveClaim do
  subject(:action) { described_class.new }

  let_it_be(:admin) { create(:user, :admin) }

  let(:messages) { action.response[:messages] }

  before { Avo::Current.user = admin }

  after { Avo::Current.user = nil }

  describe "#handle" do
    context "when the claim is pending and the player is free" do
      let(:claim) { create(:player_claim, status: "pending") }

      # Avo calls handle with fields, resource and query besides the records.
      before { action.handle(records: [ claim ], fields: {}, resource: nil, query: nil) }

      it "approves the claim on behalf of the current user" do
        expect(claim.reload).to have_attributes(status: "approved", reviewed_by: admin)
      end

      it "links the claimant to the player" do
        expect(claim.user.reload.player_id).to eq(claim.player_id)
      end

      it "sets a success message" do
        expect(messages).to contain_exactly(hash_including(type: :success, body: "Claim approved successfully"))
      end

      it "reloads the page" do
        expect(action.response[:type]).to eq(:reload)
      end
    end

    context "when the claim is a pending dispute" do
      let(:player) { create(:player) }
      let!(:owner) { create(:user, player: player) }
      let(:claim) { create(:player_claim, :dispute, player: player, status: "pending") }

      before { action.handle(records: [ claim ]) }

      it "moves the player to the disputant" do
        expect([ claim.user.reload.player_id, owner.reload.player_id ]).to eq([ player.id, nil ])
      end

      it "approves the dispute on behalf of the current user" do
        expect(claim.reload).to have_attributes(status: "approved", reviewed_by: admin)
      end
    end

    context "when the dispute is no longer pending" do
      let(:player) { create(:player) }
      let!(:owner) { create(:user, player: player) }
      let(:claim) { create(:player_claim, :dispute, player: player, status: "rejected") }

      before { action.handle(records: [ claim ]) }

      it "shows the dispute error" do
        expect(messages).to contain_exactly(hash_including(type: :error, body: "claim must be a pending dispute"))
      end

      it "leaves the player with its owner" do
        expect(owner.reload.player_id).to eq(player.id)
      end

      it "does not reload the page" do
        expect(action.response[:type]).to be_nil
      end
    end

    context "when the player is already claimed by another user" do
      let(:player) { create(:player) }
      let(:claim) { create(:player_claim, player: player, status: "pending") }

      before do
        claim
        create(:user, player: player)
        action.handle(records: [ claim ])
      end

      it "shows the translated error" do
        expect(messages).to contain_exactly(
          hash_including(type: :error, body: I18n.t("player_claims.review.errors.player_already_claimed"))
        )
      end

      it "leaves the claim pending" do
        expect(claim.reload.status).to eq("pending")
      end

      it "does not reload the page" do
        expect(action.response[:type]).to be_nil
      end
    end

    context "when the disputed player has moved to another user since the dispute was filed" do
      let(:player) { create(:player) }
      let!(:owner) { create(:user, player: player) }
      let(:claim) { create(:player_claim, :dispute, player: player, status: "pending") }
      let(:new_holder) { create(:user) }

      before do
        claim
        owner.update!(player: nil)
        new_holder.update!(player: player)
        action.handle(records: [ claim ])
      end

      it "shows the translated error" do
        expect(messages).to contain_exactly(
          hash_including(type: :error, body: I18n.t("player_claims.review.errors.holder_changed"))
        )
      end

      it "leaves the player with the new holder" do
        expect(new_holder.reload.player_id).to eq(player.id)
      end
    end

    context "when the service fails with something other than a refusal" do
      let(:claim) { create(:player_claim, status: "pending") }

      before { allow(ReviewClaimService).to receive(:approve).and_raise(ActiveRecord::RecordNotFound) }

      it "lets the error through instead of showing it as a message" do
        expect { action.handle(records: [ claim ]) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end

    context "when the claim is not pending" do
      let(:claim) { create(:player_claim, status: "rejected") }

      before { action.handle(records: [ claim ]) }

      it "shows the service error" do
        expect(messages).to contain_exactly(hash_including(type: :error, body: "claim must be pending"))
      end

      it "does not link the claimant to the player" do
        expect(claim.user.reload.player_id).to be_nil
      end
    end
  end
end
