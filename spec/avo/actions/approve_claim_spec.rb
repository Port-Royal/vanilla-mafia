# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Actions::ApproveClaim do
  subject(:action) { described_class.new }

  let_it_be(:admin) { create(:user, :admin) }

  let(:messages) { action.response[:messages] }

  before { Avo::Current.user = admin }

  describe "#handle" do
    context "when the claim is pending and the player is free" do
      let(:claim) { create(:player_claim, status: "pending") }

      before { action.handle(records: [ claim ]) }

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
      let(:owner) { create(:user) }
      let(:claim) { create(:player_claim, :dispute, player: owner.player, status: "pending") }

      before do
        owner.update!(player: create(:player))
        action.handle(records: [ claim ])
      end

      it "moves the player to the disputant" do
        expect([ claim.user.reload.player_id, owner.reload.player_id ]).to eq([ claim.player_id, nil ])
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
