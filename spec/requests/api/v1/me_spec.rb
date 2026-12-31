require "rails_helper"

RSpec.describe "API v1: me" do
  let_it_be(:player) { create(:player, name: "Mr. Wolf") }
  let_it_be(:judge) { create(:user, :judge, player:) }
  let_it_be(:token, refind: true, reload: false) { create(:api_token, user: judge, name: "Pixel 8 стол 1") }
  let_it_be(:value) { token.value }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:authorization) { "Bearer #{value}" }
  let(:headers) { { "Authorization" => authorization } }
  let(:json) { response.parsed_body }

  before { get api_v1_me_path, headers: }

  shared_examples "an unauthenticated request" do
    it "answers 401" do
      expect(response).to have_http_status(:unauthorized)
    end

    it "asks for a bearer token" do
      expect(response.headers["WWW-Authenticate"]).to eq("Bearer")
    end

    it "returns the unauthenticated error envelope" do
      expect(json).to eq("error" => { "code" => "unauthenticated", "message" => "Missing or invalid API token", "details" => {} })
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end
  end

  shared_examples "a request without access" do
    it "answers 404" do
      expect(response).to have_http_status(:not_found)
    end

    it "returns the not_found error envelope" do
      expect(json).to eq("error" => { "code" => "not_found", "message" => "Not found", "details" => {} })
    end

    it "does not ask for a token" do
      expect(response.headers["WWW-Authenticate"]).to be_nil
    end
  end

  context "with a valid token" do
    it "answers 200" do
      expect(response).to have_http_status(:ok)
    end

    it "answers with JSON" do
      expect(response.media_type).to eq("application/json")
    end

    it "returns the user and the device" do
      expect(json).to eq("user" => { "id" => judge.id, "name" => "Mr. Wolf" }, "token" => { "name" => "Pixel 8 стол 1" })
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end

    it "records the use of the token" do
      expect(token.reload.last_used_at).to be_within(5.seconds).of(Time.current)
    end
  end

  context "with a valid token of a user without a claimed player" do
    let_it_be(:admin) { create(:user, :admin, email: "admin@example.com") }
    let_it_be(:admin_token) { create(:api_token, user: admin, name: "Tablet") }
    let(:value) { admin_token.value }

    it "names the user by email" do
      expect(json).to eq("user" => { "id" => admin.id, "name" => "admin@example.com" }, "token" => { "name" => "Tablet" })
    end
  end

  context "when the user claims a player between two requests" do
    let(:claimer) { create(:user, :judge, email: "claimer@example.com") }
    let(:value) { create(:api_token, user: claimer).value }
    let(:claimed_player) { create(:player, name: "Winston") }
    let!(:user_before_claim) { response.parsed_body["user"] }

    before do
      ClaimPlayerService.call(user: claimer, player: claimed_player)
      get api_v1_me_path, headers:
    end

    it "names the user by email before the claim" do
      expect(user_before_claim).to eq("id" => claimer.id, "name" => "claimer@example.com")
    end

    it "changes the name and keeps the id after the claim" do
      expect(json["user"]).to eq("id" => user_before_claim["id"], "name" => "Winston")
    end
  end

  context "without the Authorization header" do
    let(:headers) { {} }

    it_behaves_like "an unauthenticated request"
  end

  context "with an unknown token" do
    let(:authorization) { "Bearer #{value}x" }

    it_behaves_like "an unauthenticated request"
  end

  context "with a revoked token" do
    let_it_be(:revoked) { create(:api_token, user: judge, revoked_at: 1.minute.ago) }
    let(:value) { revoked.value }

    it_behaves_like "an unauthenticated request"

    it "does not record the use" do
      expect(revoked.reload.last_used_at).to be_nil
    end
  end

  context "with the scheme in lower case" do
    let(:authorization) { "bearer #{value}" }

    it "answers 200" do
      expect(response).to have_http_status(:ok)
    end
  end

  context "with the scheme in upper case" do
    let(:authorization) { "BEARER #{value}" }

    it "answers 200" do
      expect(response).to have_http_status(:ok)
    end
  end

  context "with another scheme" do
    let(:authorization) { "Token #{value}" }

    it_behaves_like "an unauthenticated request"
  end

  context "with the token alone" do
    let(:authorization) { value }

    it_behaves_like "an unauthenticated request"
  end

  context "with text after the token" do
    let(:authorization) { "Bearer #{value} extra" }

    it_behaves_like "an unauthenticated request"
  end

  context "with text before the scheme" do
    let(:authorization) { "x Bearer #{value}" }

    it_behaves_like "an unauthenticated request"
  end

  context "with an empty bearer" do
    let(:authorization) { "Bearer " }

    it_behaves_like "an unauthenticated request"
  end

  context "with a token of a user without a protocol grant" do
    let_it_be(:user) { create(:user) }
    let_it_be(:user_token) { create(:api_token, user:) }
    let(:value) { user_token.value }

    it_behaves_like "a request without access"

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end

    it "records the use of the token" do
      expect(user_token.reload.last_used_at).to be_within(5.seconds).of(Time.current)
    end
  end

  context "when the live_protocol toggle is off" do
    let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: false) }

    it_behaves_like "a request without access"

    it "records the use of the token" do
      expect(token.reload.last_used_at).to be_within(5.seconds).of(Time.current)
    end
  end

  context "with a signed-in web session and no token" do
    let(:headers) { {} }

    before do
      sign_in judge
      get api_v1_me_path
    end

    it_behaves_like "an unauthenticated request"
  end
end
