# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Actions::RejectClaim do
  subject(:action) { described_class.new }

  let_it_be(:admin) { create(:user, :admin) }

  let(:messages) { action.response[:messages] }

  before { Avo::Current.user = admin }

  describe "#fields" do
    # Avo's actions controller declares the fields this way before it renders the modal.
    before { action.fields }

    it "asks for the rejection reason as free text" do
      expect(action.get_fields.map { |field| [ field.id, field.type ] }).to eq([ [ :rejection_reason, "text" ] ])
    end
  end

  describe "#handle" do
    context "when the claim is pending" do
      let(:claim) { create(:player_claim, status: "pending") }

      before { action.handle(records: [ claim ], fields: { rejection_reason: "Not your profile" }) }

      it "rejects the claim on behalf of the current user with the given reason" do
        expect(claim.reload).to have_attributes(
          status: "rejected", reviewed_by: admin, rejection_reason: "Not your profile"
        )
      end

      it "stamps the review time" do
        expect(claim.reload.reviewed_at).to be_present
      end

      it "does not link the claimant to the player" do
        expect(claim.user.reload.player_id).to be_nil
      end

      it "sets a success message" do
        expect(messages).to contain_exactly(hash_including(type: :success, body: "Claim rejected successfully"))
      end

      it "reloads the page" do
        expect(action.response[:type]).to eq(:reload)
      end
    end

    context "when the rejection reason is left empty" do
      let(:claim) { create(:player_claim, status: "pending") }

      before { action.handle(records: [ claim ], fields: {}) }

      it "rejects the claim without a reason" do
        expect(claim.reload).to have_attributes(status: "rejected", rejection_reason: nil)
      end
    end

    context "when the claim is a pending dispute" do
      let(:player) { create(:player) }
      let(:owner) { create(:user, player: player) }
      let(:claim) { create(:player_claim, :dispute, player: player, status: "pending") }

      before do
        owner
        action.handle(records: [ claim ], fields: { rejection_reason: "The owner proved it" })
      end

      it "rejects the dispute with the given reason" do
        expect(claim.reload).to have_attributes(status: "rejected", rejection_reason: "The owner proved it")
      end

      it "leaves the player with its current owner" do
        expect([ owner.reload.player_id, claim.user.reload.player_id ]).to eq([ player.id, nil ])
      end

      it "sets a success message" do
        expect(messages).to contain_exactly(hash_including(type: :success, body: "Claim rejected successfully"))
      end
    end

    context "when the claim is no longer pending" do
      let(:claim) { create(:player_claim, status: "approved") }

      before { action.handle(records: [ claim ], fields: { rejection_reason: "Too late" }) }

      it "shows the service error" do
        expect(messages).to contain_exactly(hash_including(type: :error, body: "claim must be pending"))
      end

      it "leaves the claim as it was" do
        expect(claim.reload).to have_attributes(status: "approved", rejection_reason: nil)
      end

      it "does not reload the page" do
        expect(action.response[:type]).to be_nil
      end
    end

    # Only the service's own refusals become messages: anything else is a bug and must not pass as a failed review.
    context "when the service fails for another reason" do
      let(:claim) { create(:player_claim, status: "pending") }

      before { allow(ReviewClaimService).to receive(:reject).and_raise(ActiveRecord::StatementInvalid) }

      it "raises" do
        expect { action.handle(records: [ claim ], fields: {}) }.to raise_error(ActiveRecord::StatementInvalid)
      end
    end

    # One failing claim stops neither the rest of the batch nor shows a success message next to its error.
    context "when only some of the selected claims are pending" do
      let(:approved_claim) { create(:player_claim, status: "approved") }
      let(:pending_claim) { create(:player_claim, status: "pending") }

      before { action.handle(records: [ approved_claim, pending_claim ], fields: { rejection_reason: "Duplicate" }) }

      it "still rejects the pending claim" do
        expect(pending_claim.reload.status).to eq("rejected")
      end

      it "shows only the error" do
        expect(messages).to contain_exactly(hash_including(type: :error, body: "claim must be pending"))
      end

      it "does not reload the page" do
        expect(action.response[:type]).to be_nil
      end
    end
  end

  # The way Avo's actions controller runs it: it declares the fields, then hands over the submitted modal form
  # with the context arguments.
  describe "#handle_action" do
    let(:claim) { create(:player_claim, status: "pending") }

    before do
      action.fields
      action.handle_action(
        fields: ActionController::Parameters.new(rejection_reason: "Not your profile"),
        current_user: admin,
        resource: Avo::Resources::PlayerClaim.new(record: claim),
        query: [ claim ],
        request: nil
      )
    end

    it "rejects the claim with the reason typed in the modal" do
      expect(claim.reload).to have_attributes(status: "rejected", rejection_reason: "Not your profile")
    end
  end

  describe "visibility" do
    subject(:action) { described_class.new(view: view, resource: Avo::Resources::PlayerClaim.new(record: claim)) }

    let(:view) { :show }

    context "when a pending claim is shown" do
      let(:claim) { build_stubbed(:player_claim, status: "pending") }

      it { expect(action.visible_in_view).to be(true) }
    end

    context "when a reviewed claim is shown" do
      let(:claim) { build_stubbed(:player_claim, status: "rejected") }

      it { expect(action.visible_in_view).to be(false) }
    end

    context "when a pending claim is listed on the index" do
      let(:view) { :index }
      let(:claim) { build_stubbed(:player_claim, status: "pending") }

      it { expect(action.visible_in_view).to be(false) }
    end
  end
end
