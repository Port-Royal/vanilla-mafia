require "rails_helper"

# The exceptions app renders error pages past the middleware that adds the Content-Security-Policy header, so the
# error pages must send the site's policy themselves, with the nonce their layout prints.
RSpec.describe "Error pages Content-Security-Policy" do
  let(:config) { Rails.application.config }
  let(:document) { Nokogiri::HTML(response.body) }
  let(:csp) { response.headers["Content-Security-Policy"] }
  let(:report_only_csp) { response.headers["Content-Security-Policy-Report-Only"] }
  let(:nonce) { csp[/script-src [^;]*'nonce-([^']+)'/, 1] }
  let(:site_policy) { config.content_security_policy.build(nil, nonce, config.content_security_policy_nonce_directives) }
  let(:scripts) { document.css("script") }
  let(:path) { "/players/missing-player" }
  let(:report_only) { false }
  let(:profile_error) { nil }

  include_context "with production error pages"

  before do
    allow(config).to receive(:content_security_policy_report_only).and_return(report_only)
    allow(PlayerProfileService).to receive(:call).and_raise(profile_error) if profile_error
    get path
  end

  shared_examples "the site's policy" do |status|
    it { expect(response).to have_http_status(status) }
    it { expect(nonce).to be_present }
    it { expect(csp).to eq(site_policy) }
    it { expect(report_only_csp).to be_nil }
    it { expect(document.at_css('meta[name="csp-nonce"]')["content"]).to eq(nonce) }
    it { expect(scripts).not_to be_empty }

    # A script without the header's nonce would be blocked, and the page would lose its JavaScript.
    it { expect(scripts.map { it["nonce"] }).to all(eq(nonce)) }

    # A nonce in style-src would switch 'unsafe-inline' off and break the inline styles the site relies on.
    it { expect(csp).to include("style-src 'self' https: 'unsafe-inline';") }
  end

  context "with a missing player" do
    it_behaves_like "the site's policy", :not_found
  end

  context "with a missing broadcast scene" do
    let(:path) { "/broadcast/intro" }

    it_behaves_like "the site's policy", :not_found

    it "does not keep the scene sandbox the failed action left on the request" do
      expect(csp).not_to include("sandbox")
    end

    # The policy has no directive that governs navigation, so the page still reloads until the scene is uploaded.
    it { expect(document.at_css('head meta[http-equiv="refresh"]')["content"]).to eq("30") }
  end

  context "with a server error" do
    let(:path) { "/players/any-player" }
    let(:profile_error) { RuntimeError.new("boom") }

    it_behaves_like "the site's policy", :internal_server_error
  end

  context "when the site's policy is report-only" do
    let(:report_only) { true }
    let(:nonce) { report_only_csp[/script-src [^;]*'nonce-([^']+)'/, 1] }

    it { expect(csp).to be_nil }
    it { expect(report_only_csp).to eq(site_policy) }
    it { expect(scripts.map { it["nonce"] }).to all(eq(nonce)) }
  end
end
