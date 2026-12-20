require "rails_helper"

RSpec.describe "OmniAuth Callbacks" do
  before do
    @previous_omniauth_test_mode = OmniAuth.config.test_mode
    OmniAuth.config.test_mode = true
  end

  after do
    OmniAuth.config.test_mode = @previous_omniauth_test_mode
    OmniAuth.config.mock_auth[:google_oauth2] = nil
  end

  let(:uid_digest) { Digest::SHA256.hexdigest("123456789")[0, 12] }

  let(:google_auth_hash) do
    OmniAuth::AuthHash.new(
      provider: "google_oauth2",
      uid: "123456789",
      info: {
        email: "test@example.com",
        name: "Test User"
      },
      extra: {
        raw_info: {
          email_verified: true
        }
      }
    )
  end

  describe "GET /users/auth/google_oauth2/callback" do
    before do
      OmniAuth.config.mock_auth[:google_oauth2] = google_auth_hash
    end

    context "when user does not exist" do
      it "creates a new user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.to change(User, :count).by(1)
      end

      it "sets provider and uid on the new user" do
        get "/users/auth/google_oauth2/callback"
        user = User.last
        expect(user.provider).to eq("google_oauth2")
        expect(user.uid).to eq("123456789")
      end

      it "sets email from OAuth data" do
        get "/users/auth/google_oauth2/callback"
        expect(User.last.email).to eq("test@example.com")
      end

      it "signs in the user" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to be_present
      end

      it "redirects after sign in" do
        get "/users/auth/google_oauth2/callback"
        expect(response).to redirect_to(root_path)
      end

      it "shows the success flash" do
        get "/users/auth/google_oauth2/callback"
        expect(flash[:notice]).to eq(I18n.t("devise.omniauth_callbacks.success", kind: "Google"))
      end
    end

    context "when the generated token misses digits and symbols" do
      before do
        allow(Devise).to receive(:friendly_token).and_call_original
        allow(Devise).to receive(:friendly_token).with(32).and_return("abcdefghABCDEFGHabcdefghABCDEFGH")
      end

      it "creates the user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.to change(User, :count).by(1)
      end

      it "signs in the user" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to eq(User.find_by(email: "test@example.com"))
      end
    end

    context "when the new user fails validation" do
      let(:google_auth_hash) do
        OmniAuth::AuthHash.new(
          provider: "google_oauth2",
          uid: "123456789",
          info: { email: "not-an-email" },
          extra: { raw_info: { email_verified: true } }
        )
      end

      before { allow(Rails.logger).to receive(:warn).and_call_original }

      it "does not create a user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.not_to change(User, :count)
      end

      it "signs nobody in" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to be_nil
      end

      it "redirects to sign in" do
        get "/users/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_user_session_path)
      end

      it "shows the failure flash" do
        get "/users/auth/google_oauth2/callback"
        expect(flash[:alert]).to eq(I18n.t("devise.omniauth_callbacks.failure", kind: "Google", reason: "invalid"))
      end

      it "does not show the success flash" do
        get "/users/auth/google_oauth2/callback"
        expect(flash[:notice]).to be_nil
      end

      it "logs the validation errors" do
        get "/users/auth/google_oauth2/callback"
        expect(Rails.logger).to have_received(:warn)
          .with(a_string_including("Google sign-up failed for uid #{uid_digest}: ", "email invalid"))
      end
    end

    context "when the generated password is rejected" do
      before do
        allow(User).to receive(:random_password).and_return("short")
        allow(Rails.logger).to receive(:warn).and_call_original
      end

      it "signs nobody in" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to be_nil
      end

      it "logs every validation error" do
        get "/users/auth/google_oauth2/callback"
        expect(Rails.logger).to have_received(:warn).with(
          a_string_including("Google sign-up failed for uid #{uid_digest}: ", "password too_short",
                             "password insufficient_diversity")
        )
      end

      it "logs the errors as a comma-separated list" do
        get "/users/auth/google_oauth2/callback"
        expect(Rails.logger).to have_received(:warn).with(/\AGoogle sign-up failed for uid \h{12}: \w+ \w+(, \w+ \w+)+\z/)
      end

      it "does not log the raw uid" do
        get "/users/auth/google_oauth2/callback"
        expect(Rails.logger).not_to have_received(:warn).with(a_string_including("123456789"))
      end
    end

    context "when another request creates the same user first" do
      let(:racing_user) { build(:user, provider: "google_oauth2", uid: "123456789", email: "racer@example.com") }

      # Created first, so a lookup by provider or by uid alone would find them instead.
      let_it_be(:other_google_user) { create(:user, provider: "google_oauth2", uid: "000", email: "other@example.com") }
      let_it_be(:other_provider_user) { create(:user, provider: "github", uid: "123456789", email: "gh@example.com") }

      before do
        allow(User).to receive(:create) do
          racing_user.save!
          raise ActiveRecord::RecordNotUnique
        end
      end

      it "signs in the user the other request created" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to eq(racing_user)
      end
    end

    context "when creating the user raises another database error" do
      before { allow(User).to receive(:create).and_raise(ActiveRecord::StatementInvalid) }

      it "does not swallow it" do
        expect { get "/users/auth/google_oauth2/callback" }.to raise_error(ActiveRecord::StatementInvalid)
      end
    end

    context "when the provider sends a blank email" do
      let(:google_auth_hash) do
        OmniAuth::AuthHash.new(
          provider: "google_oauth2",
          uid: "123456789",
          info: { email: "  " },
          extra: { raw_info: { email_verified: true } }
        )
      end

      before { allow(User).to receive(:create).and_call_original }

      it "does not try to create a user" do
        get "/users/auth/google_oauth2/callback"
        expect(User).not_to have_received(:create)
      end

      it "redirects to sign in" do
        get "/users/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when user exists with same provider and uid" do
      let!(:existing_user) do
        create(:user, provider: "google_oauth2", uid: "123456789", email: "test@example.com")
      end

      it "does not create a new user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.not_to change(User, :count)
      end

      it "signs in the existing user" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to eq(existing_user)
      end

      context "when Google does not vouch for the email" do
        # Created first, so a lookup by provider or by uid alone would find them instead.
        let_it_be(:other_google_user) do
          create(:user, provider: "google_oauth2", uid: "000", email: "other@example.com")
        end
        let_it_be(:other_provider_user) { create(:user, provider: "github", uid: "123456789", email: "gh@example.com") }

        let(:google_auth_hash) do
          OmniAuth::AuthHash.new(
            provider: "google_oauth2",
            uid: "123456789",
            info: { email: "test@example.com" },
            extra: { raw_info: { email_verified: false } }
          )
        end

        it "signs in the user linked to the uid" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to eq(existing_user)
        end
      end

      context "when the Google email no longer matches the account email" do
        let!(:existing_user) do
          create(:user, provider: "google_oauth2", uid: "123456789", email: "old@example.com")
        end

        it "signs in the existing user" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to eq(existing_user)
        end

        it "does not create a new user" do
          expect {
            get "/users/auth/google_oauth2/callback"
          }.not_to change(User, :count)
        end
      end
    end

    context "when user exists with same email but no OAuth" do
      let!(:existing_user) { create(:user, email: "test@example.com") }

      it "does not create a new user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.not_to change(User, :count)
      end

      it "links OAuth identity to existing user" do
        get "/users/auth/google_oauth2/callback"
        existing_user.reload
        expect(existing_user.provider).to eq("google_oauth2")
        expect(existing_user.uid).to eq("123456789")
      end

      it "signs in the existing user" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to eq(existing_user)
      end

      context "when the link saves" do
        before { allow(Rails.logger).to receive(:warn).and_call_original }

        it "does not log a linking failure" do
          get "/users/auth/google_oauth2/callback"
          expect(Rails.logger).not_to have_received(:warn).with(a_string_including("linking failed"))
        end
      end

      context "when the existing user cannot be saved" do
        before do
          existing_user.update_column(:locale, "xx")
          allow(Rails.logger).to receive(:warn).and_call_original
        end

        it "signs in the existing user" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to eq(existing_user)
        end

        it "leaves the account unlinked" do
          get "/users/auth/google_oauth2/callback"
          expect(existing_user.reload.provider).to be_nil
        end

        it "logs the validation errors" do
          get "/users/auth/google_oauth2/callback"
          expect(Rails.logger).to have_received(:warn)
            .with(a_string_including("Google account linking failed for user #{existing_user.id}: ", "locale inclusion"))
        end
      end

      context "when the email_verified claim is the string \"true\"" do
        let(:google_auth_hash) do
          OmniAuth::AuthHash.new(
            provider: "google_oauth2",
            uid: "123456789",
            info: { email: "test@example.com" },
            extra: { raw_info: { email_verified: "true" } }
          )
        end

        it "links the account" do
          get "/users/auth/google_oauth2/callback"
          expect(existing_user.reload.uid).to eq("123456789")
        end

        it "signs in the existing user" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to eq(existing_user)
        end
      end

      context "when the email_verified claim is the string \"false\"" do
        let(:google_auth_hash) do
          OmniAuth::AuthHash.new(
            provider: "google_oauth2",
            uid: "123456789",
            info: { email: "test@example.com" },
            extra: { raw_info: { email_verified: "false" } }
          )
        end

        it "does not link the account" do
          get "/users/auth/google_oauth2/callback"
          expect(existing_user.reload.provider).to be_nil
        end

        it "signs nobody in" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to be_nil
        end
      end

      context "when the email_verified claim is missing" do
        let(:google_auth_hash) do
          OmniAuth::AuthHash.new(
            provider: "google_oauth2",
            uid: "123456789",
            info: { email: "test@example.com" },
            extra: { raw_info: { sub: "123456789" } }
          )
        end

        it "does not link the account" do
          get "/users/auth/google_oauth2/callback"
          expect(existing_user.reload.provider).to be_nil
        end

        it "signs nobody in" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to be_nil
        end

        it "does not create a user" do
          expect {
            get "/users/auth/google_oauth2/callback"
          }.not_to change(User, :count)
        end
      end

      context "when the provider sends no raw_info" do
        let(:google_auth_hash) do
          OmniAuth::AuthHash.new(provider: "google_oauth2", uid: "123456789", info: { email: "test@example.com" })
        end

        it "signs nobody in" do
          get "/users/auth/google_oauth2/callback"
          expect(request.env["warden"].user(:user)).to be_nil
        end
      end
    end

    context "when the email's account is linked to another Google identity" do
      let!(:existing_user) do
        create(:user, provider: "google_oauth2", uid: "999999999", email: "test@example.com")
      end

      before { allow(Rails.logger).to receive(:warn).and_call_original }

      it "keeps the existing link" do
        get "/users/auth/google_oauth2/callback"
        expect(existing_user.reload.uid).to eq("999999999")
      end

      it "signs nobody in" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to be_nil
      end

      it "does not create a user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.not_to change(User, :count)
      end

      it "redirects to sign in" do
        get "/users/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_user_session_path)
      end

      it "shows the failure flash" do
        get "/users/auth/google_oauth2/callback"
        expect(flash[:alert]).to eq(I18n.t("devise.omniauth_callbacks.failure", kind: "Google", reason: "invalid"))
      end

      it "logs the refusal" do
        get "/users/auth/google_oauth2/callback"
        expect(Rails.logger).to have_received(:warn).with(
          "Google sign-in refused for user #{existing_user.id}: the account is linked to another identity " \
          "(uid #{uid_digest})"
        )
      end
    end

    context "when the email's account has a blank provider" do
      let!(:existing_user) { create(:user, provider: "", email: "test@example.com") }

      it "links the account" do
        get "/users/auth/google_oauth2/callback"
        expect(existing_user.reload.uid).to eq("123456789")
      end
    end

    context "when the provider sends no email" do
      let(:google_auth_hash) do
        OmniAuth::AuthHash.new(
          provider: "google_oauth2",
          uid: "123456789",
          info: { name: "Test User" },
          extra: { raw_info: { email_verified: true } }
        )
      end

      it "redirects to sign in" do
        get "/users/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_user_session_path)
      end
    end

    context "when the email has surrounding whitespace" do
      let!(:existing_user) { create(:user, email: "test@example.com") }

      let(:google_auth_hash) do
        OmniAuth::AuthHash.new(
          provider: "google_oauth2",
          uid: "123456789",
          info: { email: " test@example.com " },
          extra: { raw_info: { email_verified: true } }
        )
      end

      it "links to the existing account" do
        get "/users/auth/google_oauth2/callback"
        expect(existing_user.reload.uid).to eq("123456789")
      end
    end

    context "when the email's account is linked to another provider" do
      let!(:existing_user) { create(:user, provider: "github", uid: "123", email: "test@example.com") }

      it "keeps the existing link" do
        get "/users/auth/google_oauth2/callback"
        expect(existing_user.reload.provider).to eq("github")
      end

      it "signs nobody in" do
        get "/users/auth/google_oauth2/callback"
        expect(request.env["warden"].user(:user)).to be_nil
      end
    end

    context "when email is not verified" do
      let(:unverified_auth_hash) do
        OmniAuth::AuthHash.new(
          provider: "google_oauth2",
          uid: "987654321",
          info: { email: "unverified@example.com" },
          extra: { raw_info: { email_verified: false } }
        )
      end

      before do
        OmniAuth.config.mock_auth[:google_oauth2] = unverified_auth_hash
      end

      it "does not create a user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.not_to change(User, :count)
      end

      it "redirects to sign in" do
        get "/users/auth/google_oauth2/callback"
        expect(response).to redirect_to(new_user_session_path)
      end

      it "does not link to existing account" do
        create(:user, email: "unverified@example.com")
        get "/users/auth/google_oauth2/callback"
        expect(User.find_by(email: "unverified@example.com").provider).to be_nil
      end
    end

    context "when email has different casing" do
      let!(:existing_user) { create(:user, email: "test@example.com") }

      let(:mixed_case_auth_hash) do
        OmniAuth::AuthHash.new(
          provider: "google_oauth2",
          uid: "123456789",
          info: { email: "Test@Example.COM" },
          extra: { raw_info: { email_verified: true } }
        )
      end

      before do
        OmniAuth.config.mock_auth[:google_oauth2] = mixed_case_auth_hash
      end

      it "links to existing account by normalized email" do
        get "/users/auth/google_oauth2/callback"
        existing_user.reload
        expect(existing_user.provider).to eq("google_oauth2")
      end
    end

    context "when OAuth authentication fails" do
      before do
        OmniAuth.config.mock_auth[:google_oauth2] = :invalid_credentials
      end

      it "does not create a user" do
        expect {
          get "/users/auth/google_oauth2/callback"
        }.not_to change(User, :count)
      end
    end
  end
end
