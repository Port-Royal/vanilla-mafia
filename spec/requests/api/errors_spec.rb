require "rails_helper"

# Errors that never reach an API controller's rescue: a path no route matches, a body that is not JSON and an exception
# no controller rescues. Production renders them through the exceptions app, so the specs do too.
RSpec.describe "API errors outside the controllers" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }

  let!(:toggle) { create(:feature_toggle, key: "live_protocol", enabled: true) }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }

  include_context "with production error pages"

  shared_examples "an API error" do |status, code, message|
    it { expect(response).to have_http_status(status) }
    it { expect(response.media_type).to eq("application/json") }
    it { expect(json).to eq("error" => { "code" => code, "message" => message, "details" => {} }) }
    it { expect(response.headers["Cache-Control"]).to eq("private, no-store") }
  end

  context "with a path no route matches" do
    before { get "/api/v1/unknown", headers: }

    it_behaves_like "an API error", :not_found, "not_found", "Not Found"
  end

  context "with a method no route matches" do
    before { patch api_v1_me_path, headers: }

    it_behaves_like "an API error", :not_found, "not_found", "Not Found"
  end

  context "with an HTTP method Rails does not know" do
    before { process(:foo, api_v1_me_path, headers:) }

    it_behaves_like "an API error", :method_not_allowed, "method_not_allowed", "Method Not Allowed"
  end

  context "with a body that is not JSON" do
    let(:game) { create(:game) }

    before do
      post events_api_v1_game_path(game.slug), params: "{not json",
        headers: headers.merge("Content-Type" => "application/json")
    end

    it_behaves_like "an API error", :bad_request, "bad_request", "Bad Request"
  end

  context "with an exception no controller rescues" do
    before do
      allow(ApiToken).to receive(:authenticate).and_raise(RuntimeError, "secret internals")
      get api_v1_me_path, headers:
    end

    it_behaves_like "an API error", :internal_server_error, "internal_server_error", "Internal Server Error"

    it "does not leak the exception" do
      expect(response.body).not_to include("secret internals")
    end
  end

  context "with a path that only starts like an API one" do
    before { get "/apiary" }

    it { expect(response).to have_http_status(:not_found) }
    it { expect(response.media_type).to eq("text/html") }
  end

  context "with an error page requested directly" do
    before { get "/404" }

    it { expect(response.media_type).to eq("text/html") }
  end
end
