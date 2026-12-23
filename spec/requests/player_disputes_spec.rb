require "rails_helper"

RSpec.describe PlayerDisputesController do
  let_it_be(:player) { create(:player) }

  describe "RESUBMITTABLE_ERRORS" do
    it { expect(described_class::RESUBMITTABLE_ERRORS).to be_frozen }
  end

  describe "GET /players/:player_id/dispute/new" do
    context "when not signed in" do
      before { get new_player_dispute_path(player) }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when signed in" do
      let(:user) { create(:user) }

      before do
        sign_in user
        get new_player_dispute_path(player)
      end

      it "returns success" do
        expect(response).to have_http_status(:ok)
      end

      it "renders the title with the player nickname" do
        expect(response.body).to include(I18n.t("player_disputes.new.title", player_name: player.name))
      end

      it "renders the dispute rules above the form" do
        assert_select ".dispute-rules", text: /#{Regexp.escape(I18n.t("player_disputes.new.rules").first)}/
      end

      it "does not use the description as a placeholder" do
        assert_select "textarea[placeholder]", count: 0
      end

      it "renders the selfie file upload field accepting only the selfie types" do
        assert_select "input[type=file][name='dispute[selfie]'][accept=?]", "image/jpeg,image/png,image/webp"
      end

      it "renders the documents file upload field with multiple attribute" do
        assert_select "input[type=file][name='dispute[documents][]'][multiple]"
      end

      it "renders the documents file upload field accepting only the document types" do
        assert_select "input[type=file][name='dispute[documents][]'][accept=?]",
                      "image/jpeg,image/png,image/webp,application/pdf"
      end

      it "renders no error block" do
        assert_select ".vm-errors", count: 0
      end

      it "renders the file deletion disclaimer" do
        expect(response.body).to include(I18n.t("player_disputes.new.files_disclaimer"))
      end
    end

    context "when signed in and the player does not exist" do
      let(:user) { create(:user) }

      before do
        sign_in user
        get new_player_dispute_path(player_slug: "no-such-player")
      end

      it "returns not found" do
        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "POST /players/:player_id/dispute" do
    context "when not signed in" do
      before { post player_dispute_path(player), params: { dispute: { evidence: "This is my profile" } } }

      it "redirects to sign in" do
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when signed in and the player does not exist" do
      let(:user) { create(:user) }
      let(:request_dispute) do
        post player_dispute_path(player_slug: "no-such-player"), params: { dispute: { evidence: "This is my profile" } }
      end

      before { sign_in user }

      it "returns not found" do
        request_dispute

        expect(response).to have_http_status(:not_found)
      end

      it "files no dispute" do
        expect { request_dispute }.not_to change(PlayerClaim, :count)
      end
    end

    context "when the evidence is sent as a nested hash" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }
      let(:request_dispute) do
        post player_dispute_path(player), params: { dispute: { evidence: { text: "This is my profile" } } }
      end

      before do
        owner
        sign_in user
      end

      it "files no dispute" do
        expect { request_dispute }.not_to change(PlayerClaim, :count)
      end

      it "treats the evidence as blank" do
        request_dispute

        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.evidence_blank")
      end
    end

    context "when player is claimed by another user and params are valid" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }

      before { owner }

      it "redirects to the player page with a success notice" do
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile" } }

        expect(response).to redirect_to(player_path(player))
        expect(flash[:notice]).to eq(I18n.t("player_disputes.create.pending"))
      end

      it "stores the entered evidence on the dispute claim" do
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile" } }

        expect(PlayerClaim.last.evidence).to eq("This is my profile")
      end
    end

    context "when player is claimed and files are attached" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }
      let(:selfie) { fixture_file_upload("selfie.jpg", "image/jpeg") }
      let(:document) { fixture_file_upload("document.pdf", "application/pdf") }

      before { owner }

      it "attaches selfie and documents to the dispute claim" do
        sign_in user
        post player_dispute_path(player), params: {
          dispute: { evidence: "This is my profile", selfie: selfie, documents: [ document ] }
        }

        claim = PlayerClaim.last
        expect(claim.selfie).to be_attached
        expect(claim.documents).to be_attached
      end
    end

    context "when the selfie is of a type that is not accepted" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }
      let(:selfie) { fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf") }
      let(:request_dispute) do
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile", selfie: selfie } }
      end

      before do
        owner
        sign_in user
      end

      it "files no dispute" do
        expect { request_dispute }.not_to change(PlayerClaim, :count)
      end

      it "re-renders the form with unprocessable content status" do
        request_dispute

        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        request_dispute

        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.invalid_selfie")
      end

      it "asks to choose the files again" do
        request_dispute

        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/
      end

      it "keeps the entered evidence" do
        request_dispute

        assert_select "textarea[name='dispute[evidence]']", text: "This is my profile"
      end

      it "sets no flash alert" do
        request_dispute

        expect(flash[:alert]).to be_nil
      end
    end

    context "when a document is of a type that is not accepted" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }
      let(:document) { fixture_file_upload(Rails.root.join("spec/fixtures/files/notes.txt"), "text/plain") }
      let(:request_dispute) do
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile", documents: [ document ] } }
      end

      before do
        owner
        sign_in user
      end

      it "files no dispute" do
        expect { request_dispute }.not_to change(PlayerClaim, :count)
      end

      it "re-renders the form with unprocessable content status" do
        request_dispute

        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        request_dispute

        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.invalid_documents")
      end

      it "asks to choose the files again" do
        request_dispute

        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/
      end

      it "keeps the entered evidence" do
        request_dispute

        assert_select "textarea[name='dispute[evidence]']", text: "This is my profile"
      end

      it "sets no flash alert" do
        request_dispute

        expect(flash[:alert]).to be_nil
      end
    end

    context "when user already has a player" do
      let_it_be(:own_player) { create(:player) }
      let(:user) { create(:user, player: own_player) }

      before do
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile" } }
      end

      it "re-renders the form with unprocessable content status" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.already_has_player")
      end

      it "does not ask to choose the files again" do
        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/, count: 0
      end

      it "keeps the entered evidence" do
        assert_select "textarea[name='dispute[evidence]']", text: "This is my profile"
      end
    end

    context "when player is not claimed" do
      let(:unclaimed_player) { create(:player) }
      let(:user) { create(:user) }

      before do
        sign_in user
        post player_dispute_path(unclaimed_player), params: { dispute: { evidence: "This is my profile" } }
      end

      it "re-renders the form with unprocessable content status" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.player_not_claimed")
      end

      it "does not ask to choose the files again" do
        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/, count: 0
      end

      it "renders the form for the disputed player" do
        assert_select "form[action=?]", player_dispute_path(unclaimed_player)
      end
    end

    context "when the evidence param is missing" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }
      let(:selfie) { fixture_file_upload("selfie.jpg", "image/jpeg") }

      before do
        owner
        sign_in user
        post player_dispute_path(player), params: { dispute: { selfie: selfie } }
      end

      it "re-renders the form with unprocessable content status" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the blank evidence error" do
        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.evidence_blank")
      end

      it "asks to choose the files again" do
        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/
      end
    end

    context "when evidence is blank" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }

      before do
        owner
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "" } }
      end

      it "re-renders the form with unprocessable content status" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.evidence_blank")
      end

      it "asks to choose the files again" do
        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/
      end
    end

    context "when user already has a pending dispute" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }
      let(:other_player) { create(:player) }
      let(:other_owner) { create(:user, player: other_player) }

      before do
        owner
        other_owner
        create(:player_claim, :dispute, user: user, player: other_player)
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile" } }
      end

      it "re-renders the form with unprocessable content status" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.already_pending")
      end

      it "does not ask to choose the files again" do
        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/, count: 0
      end
    end

    context "when user already disputed this player" do
      let(:user) { create(:user) }
      let(:owner) { create(:user, player: player) }

      before do
        owner
        create(:player_claim, :dispute, user: user, player: player, status: "rejected")
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "This is my profile" } }
      end

      it "re-renders the form with unprocessable content status" do
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "shows the error above the form" do
        assert_select ".vm-errors p", text: I18n.t("player_disputes.create.errors.dispute_already_exists")
      end

      it "does not ask to choose the files again" do
        assert_select ".vm-errors", text: /#{Regexp.escape(I18n.t("player_disputes.new.choose_files_again"))}/, count: 0
      end
    end

    context "when the entered evidence contains HTML" do
      let(:user) { create(:user) }

      before do
        sign_in user
        post player_dispute_path(player), params: { dispute: { evidence: "<b>x</b>" } }
      end

      it "keeps the evidence as escaped text" do
        assert_select "textarea[name='dispute[evidence]']", text: "<b>x</b>"
      end

      it "renders no markup from the evidence" do
        assert_select "textarea[name='dispute[evidence]'] b", count: 0
      end
    end
  end
end
