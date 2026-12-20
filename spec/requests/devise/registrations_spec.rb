require "rails_helper"

RSpec.describe "Devise::Registrations" do
  describe "DELETE /users" do
    let(:user) { create(:user) }

    before { sign_in user }

    context "when the user has no dependent rows" do
      it "deletes the account" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
      end

      it "redirects to the home page with a goodbye notice" do
        delete user_registration_path

        expect(response).to redirect_to(root_path)
        expect(flash[:notice]).to eq(I18n.t("devise.registrations.destroyed"))
      end
    end

    context "when the user authored news" do
      let!(:article) { create(:news, :published, author: user) }

      it "deletes the account and keeps the article without an author" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
        expect(article.reload.author_id).to be_nil
      end
    end

    context "when the user authored a game breakdown" do
      let!(:breakdown) { create(:game_breakdown, author: user) }

      it "deletes the account and keeps the breakdown without an author" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
        expect(breakdown.reload.author_id).to be_nil
      end
    end

    context "when the user has a podcast playback position" do
      let!(:position) { create(:playback_position, user: user) }

      it "deletes the account and the playback position" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
        expect(PlaybackPosition.exists?(position.id)).to be false
      end
    end

    context "when the user is linked to a Telegram author" do
      let!(:telegram_author) { create(:telegram_author, user: user) }

      it "deletes the account and keeps the Telegram author unlinked" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
        expect(telegram_author.reload.user_id).to be_nil
      end
    end

    context "when the user reviewed a player claim" do
      let!(:claim) { create(:player_claim, status: "approved", reviewed_by: user, reviewed_at: Time.current) }

      it "deletes the account and keeps the claim without a reviewer" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
        expect(claim.reload.reviewed_by_id).to be_nil
      end
    end

    context "when the user filed a player claim" do
      let!(:claim) { create(:player_claim, user: user) }

      it "deletes the account and the claim" do
        delete user_registration_path

        expect(User.exists?(user.id)).to be false
        expect(PlayerClaim.exists?(claim.id)).to be false
      end
    end
  end
end
