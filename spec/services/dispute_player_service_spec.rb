require "rails_helper"

RSpec.describe DisputePlayerService do
  # A copy of the fixture padded past PlayerClaim::MAX_FILE_SIZE, so its type is still recognised.
  def oversized_upload(fixture, content_type)
    file = Tempfile.new([ "oversized", File.extname(fixture) ])
    IO.copy_stream(Rails.root.join("spec/fixtures/files", fixture).to_s, file)
    file.truncate(PlayerClaim::MAX_FILE_SIZE + 1)
    Rack::Test::UploadedFile.new(file.path, content_type, original_filename: fixture)
  end

  describe ".call" do
    subject(:result) do
      described_class.call(user: user, player: player, evidence: evidence, selfie: selfie, documents: documents)
    end

    let_it_be(:player) { create(:player) }
    let_it_be(:owner) { create(:user, player: player) }
    let_it_be(:other_player) { create(:player) }
    let_it_be(:user) { create(:user) }

    let(:evidence) { "This is my profile, here is proof." }
    let(:selfie) { nil }
    let(:documents) { nil }

    shared_examples "a rejected dispute" do |error|
      it "returns a failure with the #{error} error" do
        expect(result).to eq(described_class::Result.new(success: false, claim: nil, error: error))
      end

      it "files no claim" do
        expect { result }.not_to change(PlayerClaim, :count)
      end

      it "sends no email" do
        expect { result }.not_to have_enqueued_mail(DisputeMailer, :dispute_filed)
      end

      it "stores no file" do
        expect { result }.not_to change(ActiveStorage::Blob, :count)
      end

      it "attaches no file" do
        expect { result }.not_to change(ActiveStorage::Attachment, :count)
      end
    end

    shared_examples "a dispute rejected before locking" do |error|
      before { allow(user).to receive(:lock!).and_call_original }

      it_behaves_like "a rejected dispute", error

      it "takes no row lock" do
        result

        expect(user).not_to have_received(:lock!)
      end
    end

    shared_examples "a filed dispute" do
      it "returns a success with the claim" do
        expect(result).to have_attributes(success: true, claim: an_instance_of(PlayerClaim), error: nil)
      end

      it "files one claim" do
        expect { result }.to change(PlayerClaim, :count).by(1)
      end

      it "files a pending dispute by the user for the player against its holder" do
        expect(result.claim.reload).to have_attributes(
          user: user, player: player, status: "pending", dispute: true, disputed_user: owner, evidence: evidence
        )
      end

      it "emails the dispute" do
        expect { result }.to have_enqueued_mail(DisputeMailer, :dispute_filed).with(an_instance_of(PlayerClaim))
      end
    end

    it_behaves_like "a filed dispute"

    it "attaches no selfie" do
      expect(result.claim.selfie).not_to be_attached
    end

    it "attaches no documents" do
      expect(result.claim.documents).not_to be_attached
    end

    context "with a selfie" do
      let(:selfie) { fixture_file_upload(Rails.root.join("spec/fixtures/files/selfie.jpg"), "image/jpeg") }

      it_behaves_like "a filed dispute"

      it "attaches the selfie" do
        expect(result.claim.reload.selfie.filename.to_s).to eq("selfie.jpg")
      end
    end

    context "with documents" do
      let(:documents) do
        [
          fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf"),
          fixture_file_upload(Rails.root.join("spec/fixtures/files/selfie.jpg"), "image/jpeg")
        ]
      end

      it_behaves_like "a filed dispute"

      it "attaches the documents" do
        expect(result.claim.reload.documents.map { |doc| doc.filename.to_s }).to contain_exactly("document.pdf", "selfie.jpg")
      end
    end

    context "with an empty documents list" do
      let(:documents) { [] }

      it_behaves_like "a filed dispute"

      it "attaches no documents" do
        expect(result.claim.documents).not_to be_attached
      end
    end

    context "with a selfie of a type that is not accepted" do
      let(:selfie) { fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf") }

      it_behaves_like "a rejected dispute", :invalid_selfie
    end

    context "with a document of a type that is not accepted" do
      let(:documents) do
        [
          fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf"),
          fixture_file_upload(Rails.root.join("spec/fixtures/files/notes.txt"), "text/plain")
        ]
      end

      it_behaves_like "a rejected dispute", :invalid_documents
    end

    context "with more documents than allowed" do
      let(:documents) do
        Array.new(PlayerClaim::MAX_DOCUMENTS + 1) do
          fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf")
        end
      end

      it_behaves_like "a rejected dispute", :invalid_documents
    end

    context "with a selfie larger than allowed" do
      let(:selfie) { oversized_upload("selfie.jpg", "image/jpeg") }

      it_behaves_like "a rejected dispute", :invalid_selfie
    end

    context "with a document larger than allowed" do
      let(:documents) { [ oversized_upload("document.pdf", "application/pdf") ] }

      it_behaves_like "a rejected dispute", :invalid_documents
    end

    context "with an invalid selfie and invalid documents" do
      let(:selfie) { fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf") }
      let(:documents) { [ fixture_file_upload(Rails.root.join("spec/fixtures/files/notes.txt"), "text/plain") ] }

      it_behaves_like "a rejected dispute", :invalid_selfie
    end

    context "when called without attachments" do
      subject(:result) { described_class.call(user: user, player: player, evidence: evidence) }

      it_behaves_like "a filed dispute"

      it "attaches no selfie" do
        expect(result.claim.selfie).not_to be_attached
      end

      it "attaches no documents" do
        expect(result.claim.documents).not_to be_attached
      end
    end

    context "when the user has a rejected claim for another player" do
      before { create(:player_claim, user: user, player: other_player, status: "rejected") }

      it_behaves_like "a filed dispute"
    end

    context "when another user's dispute for the player was settled" do
      before { create(:player_claim, :dispute, player: player, status: "rejected") }

      it_behaves_like "a filed dispute"
    end

    context "when evidence is empty" do
      let(:evidence) { "" }

      it_behaves_like "a dispute rejected before locking", :evidence_blank
    end

    context "when evidence is only whitespace" do
      let(:evidence) { "   " }

      it_behaves_like "a dispute rejected before locking", :evidence_blank
    end

    context "when evidence is missing" do
      let(:evidence) { nil }

      it_behaves_like "a dispute rejected before locking", :evidence_blank
    end

    context "when the user already holds a player" do
      let(:user) { create(:user, player: other_player) }

      it_behaves_like "a dispute rejected before locking", :already_has_player
    end

    context "when the player is free" do
      let(:player) { other_player }

      it_behaves_like "a dispute rejected before locking", :player_not_claimed
    end

    context "when the user already has a pending dispute" do
      before do
        create(:user, player: other_player)
        create(:player_claim, :dispute, user: user, player: other_player, status: "pending")
      end

      it_behaves_like "a dispute rejected before locking", :already_pending
    end

    context "when the user already disputed the player" do
      before { create(:player_claim, :dispute, user: user, player: player, status: "rejected") }

      it_behaves_like "a dispute rejected before locking", :dispute_already_exists
    end

    shared_examples "a dispute rejected under the lock" do |error|
      before { allow(PlayerClaim).to receive(:create!).and_call_original }

      it_behaves_like "a rejected dispute", error

      it "does not attempt the insert" do
        result

        expect(PlayerClaim).not_to have_received(:create!)
      end
    end

    # The checks are repeated under the row locks: the records the service got may be stale by then.
    context "when the user takes a player before the lock" do
      let(:user) { create(:user) }

      before { User.where(id: user.id).update_all(player_id: other_player.id) }

      it_behaves_like "a dispute rejected under the lock", :already_has_player
    end

    context "when the player is freed before the lock" do
      let(:player) { Player.find(other_player.id) }

      before do
        create(:user, player: other_player)
        player.user
        User.where(player_id: other_player.id).update_all(player_id: nil)
      end

      it_behaves_like "a dispute rejected under the lock", :player_not_claimed
    end

    context "when the user files another dispute before the lock" do
      before { allow(user).to receive(:pending_dispute?).and_return(false, true) }

      it_behaves_like "a dispute rejected under the lock", :already_pending
    end

    context "when the user's dispute for the player is recorded before the insert" do
      before do
        create(:player_claim, :dispute, user: user, player: player, status: "rejected")
        allow(PlayerClaim).to receive(:exists?).and_return(false)
      end

      it_behaves_like "a rejected dispute", :dispute_already_exists
    end

    # An attachment error is reported only when it is the claim's only problem: fixing the file would not help
    # otherwise.
    context "when the user's dispute for the player is recorded before an insert with an invalid selfie" do
      let(:selfie) { fixture_file_upload(Rails.root.join("spec/fixtures/files/document.pdf"), "application/pdf") }

      before do
        create(:player_claim, :dispute, user: user, player: player, status: "rejected")
        allow(PlayerClaim).to receive(:exists?).and_return(false)
      end

      it_behaves_like "a rejected dispute", :dispute_already_exists
    end

    context "when the insert hits the unique index" do
      before { allow(PlayerClaim).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique) }

      it_behaves_like "a rejected dispute", :dispute_already_exists
    end

    context "when the insert fails for another reason" do
      before { allow(PlayerClaim).to receive(:create!).and_raise(ActiveRecord::StatementInvalid) }

      it "lets the error through" do
        expect { result }.to raise_error(ActiveRecord::StatementInvalid)
      end
    end

    # A failed insert rolls back the service's transaction, so a concurrent change has to land after it, when the
    # service locks the rows again to tell why the insert failed.
    context "when the insert is invalid" do
      let(:lock_calls) { Hash.new(0) }

      before { allow(PlayerClaim).to receive(:create!).and_raise(ActiveRecord::RecordInvalid.new(PlayerClaim.new)) }

      it_behaves_like "a rejected dispute", :dispute_already_exists

      context "when the user has taken a player since" do
        before do
          allow(user).to receive(:lock!).and_wrap_original do |original, *args|
            lock_calls[:user] += 1
            User.where(id: user.id).update_all(player_id: other_player.id) if lock_calls[:user] == 2
            original.call(*args)
          end
        end

        it_behaves_like "a rejected dispute", :already_has_player
      end

      context "when the player has been freed since" do
        before do
          allow(player).to receive(:lock!).and_wrap_original do |original, *args|
            lock_calls[:player] += 1
            User.where(player_id: player.id).update_all(player_id: nil) if lock_calls[:player] == 2
            original.call(*args)
          end
        end

        it_behaves_like "a rejected dispute", :player_not_claimed
      end
    end
  end
end
