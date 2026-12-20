require "rails_helper"

# The exceptions app renders error pages inside the middleware that adds the Permissions-Policy header, so an error
# page must get the header on its way out through that middleware, the same one every other page gets.
RSpec.describe "Error pages Permissions-Policy" do
  let(:policy) { response.headers["Permissions-Policy"] }
  let(:policy_headers) { response.headers.keys.grep(/permissions-policy/i) }
  let(:path) { "/players/missing-player" }
  let(:profile_error) { nil }

  include_context "with production error pages"

  before do
    allow(PlayerProfileService).to receive(:call).and_raise(profile_error) if profile_error
    get path
  end

  shared_examples "the site's policy" do |status|
    it { expect(response).to have_http_status(status) }
    it { expect(policy).to eq(PermissionsPolicyHeader::HEADER_VALUE) }
    it { expect(policy_headers).to eq([ "permissions-policy" ]) }
  end

  context "with a normal page" do
    let(:path) { "/" }

    it_behaves_like "the site's policy", :ok
  end

  context "with a missing player" do
    it_behaves_like "the site's policy", :not_found
  end

  context "with a missing broadcast scene" do
    let(:path) { "/broadcast/intro" }

    it_behaves_like "the site's policy", :not_found
  end

  context "with a server error" do
    let(:path) { "/players/any-player" }
    let(:profile_error) { RuntimeError.new("boom") }

    it_behaves_like "the site's policy", :internal_server_error
  end

  # Requested directly, these are ordinary requests: the middleware adds the header once, as on any page.
  %w[404 422 500].each do |code|
    context "with GET /#{code}" do
      let(:path) { "/#{code}" }

      it_behaves_like "the site's policy", code.to_i
    end
  end
end
