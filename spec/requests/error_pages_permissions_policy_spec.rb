require "rails_helper"

# The exceptions app renders error pages inside the middleware that adds the Permissions-Policy header, so an error
# page must get the header on its way out through that middleware, the same one every other page gets.
RSpec.describe "Error pages Permissions-Policy" do
  let(:policy) { response.headers["permissions-policy"] }
  let(:path) { "/players/missing-player" }
  let(:stack) { Rails.application.middleware.middlewares }

  include_context "with production error pages"

  # The request goes in the shared examples' own group, so a context's stubs are in place before it is made. Only the
  # value is checked: a test response keeps its headers in a Rack::Headers, which would merge a second header into
  # one key, so the single header is the middleware spec's to check, on the plain Hash a Rack app may return.
  shared_examples "the site's policy" do |status|
    before { get path }

    it { expect(response).to have_http_status(status) }
    it { expect(policy).to eq(PermissionsPolicyHeader::HEADER_VALUE) }
  end

  # Placed below ShowExceptions, the middleware never sees the error pages the exceptions app renders.
  it { expect(stack.index(PermissionsPolicyHeader)).to be < stack.index(ActionDispatch::ShowExceptions) }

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

    before { allow(PlayerProfileService).to receive(:call).and_raise(RuntimeError, "boom") }

    it_behaves_like "the site's policy", :internal_server_error
  end

  # Requested directly, these are ordinary requests that pass through the middleware once, as any page does.
  %w[404 422 500].each do |code|
    context "with GET /#{code}" do
      let(:path) { "/#{code}" }

      it_behaves_like "the site's policy", code.to_i
    end
  end
end
