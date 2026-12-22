require "rails_helper"

RSpec.describe ApiTokensController do
  let_it_be(:player) { create(:player) }
  let_it_be(:judge) { create(:user, :judge, player:) }
  let_it_be(:user) { create(:user, player: create(:player)) }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:current_user) { judge }

  before { sign_in current_user }

  describe "POST /profile/api_tokens" do
    let(:name) { "Pixel 8 стол 1" }
    let(:create_token) { post profile_api_tokens_path, params: { api_token: { name: } } }

    context "when the user is a judge" do
      it "creates a token of the user" do
        expect { create_token }.to change { judge.api_tokens.where(name:).count }.from(0).to(1)
      end

      context "with the token created" do
        let(:token) { judge.api_tokens.last }

        before { create_token }

        it "redirects to the token panel of the profile" do
          expect(response).to redirect_to(edit_profile_path(anchor: "api-tokens"))
        end

        it "redirects with 303" do
          expect(response).to have_http_status(:see_other)
        end

        it "hands the token id and value to the next page" do
          expect(flash[:api_token].keys).to contain_exactly("id", "value")
        end

        it "hands over the id of the new token" do
          expect(flash[:api_token]["id"]).to eq(token.id)
        end

        it "hands over the value that matches the stored digest" do
          expect(ApiToken.digest(flash[:api_token]["value"])).to eq(token.token_digest)
        end
      end
    end

    context "with a blank name" do
      let(:name) { " " }

      it "creates no token" do
        expect { create_token }.not_to change(ApiToken, :count)
      end

      context "with the request made" do
        before { create_token }

        it "redirects to the top of the profile, where the alert is" do
          expect(response).to redirect_to(edit_profile_path)
        end

        it "redirects with 303" do
          expect(response).to have_http_status(:see_other)
        end

        it "explains the error" do
          expect(flash[:alert]).to eq(ApiToken.new.tap(&:validate).errors.full_messages_for(:name).to_sentence)
        end

        it "hands over no value" do
          expect(flash[:api_token]).to be_nil
        end
      end
    end

    context "with params outside the name" do
      let(:other) { create(:user, :judge) }

      it "ignores the owner from the params" do
        post profile_api_tokens_path, params: { api_token: { name:, user_id: other.id } }
        expect(ApiToken.last.user).to eq(judge)
      end
    end

    context "when the user has no protocol grant" do
      let(:current_user) { user }

      it "answers 404" do
        create_token
        expect(response).to have_http_status(:not_found)
      end

      it "creates no token" do
        expect { create_token }.not_to change(ApiToken, :count)
      end
    end

    context "when the live_protocol toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: false) }

      it "answers 404" do
        create_token
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when only the music_sync toggle is on" do
      let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }

      it "creates a token of the user" do
        expect { create_token }.to change { judge.api_tokens.count }.by(1)
      end
    end

    context "when the judge has no claimed player" do
      let_it_be(:judge_without_player) { create(:user, :judge) }
      let(:current_user) { judge_without_player }

      it "answers 404" do
        create_token
        expect(response).to have_http_status(:not_found)
      end

      it "creates no token" do
        expect { create_token }.not_to change(ApiToken, :count)
      end
    end
  end

  describe "DELETE /profile/api_tokens/:id" do
    let!(:token) { create(:api_token, user: judge) }
    let(:revoke) { delete profile_api_token_path(token) }

    context "when the token belongs to the judge" do
      let!(:kept) { create(:api_token, user: judge) }
      let!(:token) { create(:api_token, user: judge) }

      before { revoke }

      it "keeps the other tokens of the judge active" do
        expect(kept.reload.revoked_at).to be_nil
      end

      it "revokes the token" do
        expect(token.reload.revoked_at).to be_present
      end

      it "keeps the token in the database" do
        expect(ApiToken.exists?(token.id)).to be(true)
      end

      it "redirects to the token panel of the profile" do
        expect(response).to redirect_to(edit_profile_path(anchor: "api-tokens"))
      end

      it "redirects with 303" do
        expect(response).to have_http_status(:see_other)
      end
    end

    context "when the token is already revoked" do
      let!(:token) { create(:api_token, user: judge, revoked_at: Time.zone.local(2026, 1, 1)) }

      before { revoke }

      it "answers 404" do
        expect(response).to have_http_status(:not_found)
      end

      it "keeps the first revocation time" do
        expect(token.reload.revoked_at).to eq(Time.zone.local(2026, 1, 1))
      end
    end

    context "when the token belongs to another judge" do
      let!(:token) { create(:api_token, user: create(:user, :judge)) }

      before { revoke }

      it "answers 404" do
        expect(response).to have_http_status(:not_found)
      end

      it "does not revoke it" do
        expect(token.reload.revoked_at).to be_nil
      end
    end

    context "when the user lost the protocol grant" do
      let!(:token) { create(:api_token, user:) }
      let(:current_user) { user }

      before { revoke }

      it "revokes the token" do
        expect(token.reload.revoked_at).to be_present
      end

      it "redirects to the token panel of the profile" do
        expect(response).to redirect_to(edit_profile_path(anchor: "api-tokens"))
      end
    end

    context "when the live_protocol toggle is off" do
      let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: false) }

      before { revoke }

      it "revokes the token" do
        expect(token.reload.revoked_at).to be_present
      end
    end

    context "when the user has no claimed player" do
      let_it_be(:judge_without_player) { create(:user, :judge) }
      let!(:token) { create(:api_token, user: judge_without_player) }
      let(:current_user) { judge_without_player }

      before { revoke }

      it "revokes the token" do
        expect(token.reload.revoked_at).to be_present
      end
    end
  end

  context "when not signed in" do
    before do
      sign_out judge
      post profile_api_tokens_path, params: { api_token: { name: "x" } }
    end

    it "redirects to sign in" do
      expect(response).to redirect_to(new_user_session_path)
    end
  end
end
