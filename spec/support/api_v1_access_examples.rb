# Access denial shared by every /api/v1 endpoint. The including group defines `request!(headers)`, which makes the
# request under test with the given headers, and `json`, the parsed response body. `toggle:` names the feature toggle
# the endpoint's access needs (the music endpoints use music_sync).
RSpec.shared_examples "an API v1 endpoint behind a token" do |toggle: "live_protocol"|
  let_it_be(:api_user_without_grant) { create(:user) }
  let_it_be(:token_without_grant) { create(:api_token, user: api_user_without_grant) }
  let_it_be(:revoked_token) { create(:api_token, user: create(:user, :judge), revoked_at: 1.minute.ago) }

  shared_examples "an unauthenticated API request" do
    it "answers 401 with the unauthenticated error" do
      expect([ response.status, json ]).to eq([ 401, { "error" => { "code" => "unauthenticated", "message" => "Missing or invalid API token", "details" => {} } } ])
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end
  end

  shared_examples "an API request without access" do
    it "answers 404 with the not_found error" do
      expect([ response.status, json ]).to eq([ 404, { "error" => { "code" => "not_found", "message" => "Not found", "details" => {} } } ])
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end
  end

  context "without a token" do
    before { request!({}) }

    it_behaves_like "an unauthenticated API request"
  end

  context "with a revoked token" do
    before { request!("Authorization" => "Bearer #{revoked_token.value}") }

    it_behaves_like "an unauthenticated API request"
  end

  context "with a token of a user without a protocol grant" do
    before { request!("Authorization" => "Bearer #{token_without_grant.value}") }

    it_behaves_like "an API request without access"
  end

  context "when the #{toggle} toggle is off" do
    before do
      FeatureToggle.find_by!(key: toggle).update!(enabled: false)
      request!("Authorization" => "Bearer #{api_token.value}")
    end

    it_behaves_like "an API request without access"
  end
end
