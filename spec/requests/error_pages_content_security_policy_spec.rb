require "rails_helper"

# The exceptions app renders error pages past the middleware that adds the Content-Security-Policy header, so the
# error pages must send the site's policy themselves, with the nonce their layout prints.
RSpec.describe "Error pages Content-Security-Policy" do
  let(:env_config) { Rails.application.env_config }
  let(:site_policy) { env_config[ActionDispatch::ContentSecurityPolicy::Request::POLICY] }
  let(:nonce_directives) { env_config[ActionDispatch::ContentSecurityPolicy::Request::NONCE_DIRECTIVES] }
  let(:expected_policy) { site_policy }
  let(:document) { Nokogiri::HTML(response.body) }
  let(:csp) { response.headers["Content-Security-Policy"] }
  let(:report_only_csp) { response.headers["Content-Security-Policy-Report-Only"] }
  let(:csp_headers) { response.headers.keys.grep(/content-security-policy/i) }
  let(:nonce) { csp[/script-src [^;]*'nonce-([^']+)'/, 1] }
  let(:meta_nonce) { document.at_css('meta[name="csp-nonce"]')["content"] }
  # Built with the nonce read back from the header itself, so this alone does not prove the nonce is the page's one:
  # the meta tag and <script> nonce examples check that.
  let(:expected_header) { expected_policy.build(nil, nonce, nonce_directives) }
  let(:scripts) { document.css("script") }
  let(:path) { "/players/missing-player" }
  let(:env_overrides) { {} }
  let(:profile_error) { nil }

  include_context "with production error pages"

  before do
    allow(Rails.application).to receive(:env_config).and_wrap_original { |original| original.call.merge(env_overrides) }
    allow(PlayerProfileService).to receive(:call).and_raise(profile_error) if profile_error
    get path
  end

  shared_examples "the site's policy" do |status|
    it { expect(response).to have_http_status(status) }
    it { expect(nonce).to be_present }
    it { expect(csp_headers).to eq([ "content-security-policy" ]) }
    it { expect(csp).to eq(expected_header) }
    it { expect(report_only_csp).to be_nil }
    it { expect(meta_nonce).to eq(nonce) }
    it { expect(scripts).not_to be_empty }

    # A script without the header's nonce would be blocked, and the page would lose its JavaScript.
    it { expect(scripts.map { it["nonce"] }).to all(eq(nonce)) }

    # A nonce in style-src would switch 'unsafe-inline' off and break the inline styles the site relies on.
    it { expect(csp).to include("style-src 'self' https: 'unsafe-inline';") }
  end

  context "with a missing player" do
    it_behaves_like "the site's policy", :not_found
    it { expect(csp).to include("frame-ancestors 'none'") }
  end

  context "with a missing broadcast scene" do
    let(:path) { "/broadcast/intro" }
    let(:expected_policy) { site_policy.clone.tap { it.frame_ancestors :self } }

    it_behaves_like "the site's policy", :not_found

    it "does not keep the scene sandbox the failed action left on the request" do
      expect(csp).not_to include("sandbox")
    end

    # The admin page previews each scene in a frame: the 404 page must let the site frame it, or it never reloads there.
    it { expect(csp).to include("frame-ancestors 'self'") }

    # The policy has no directive that governs navigation, so the page still reloads until the scene is uploaded.
    it { expect(document.at_css('head meta[http-equiv="refresh"]')["content"]).to eq("30") }

    # The page's policy is a copy: the site's own keeps denying every frame.
    it { expect(site_policy.directives["frame-ancestors"]).to eq([ "'none'" ]) }
  end

  context "with a server error" do
    let(:path) { "/players/any-player" }
    let(:profile_error) { RuntimeError.new("boom") }

    it_behaves_like "the site's policy", :internal_server_error
  end

  # Requested directly, these go through the middleware as well, which leaves the error page's own header alone.
  %w[404 422 500].each do |code|
    context "with GET /#{code}" do
      let(:path) { "/#{code}" }

      it_behaves_like "the site's policy", code.to_i
    end
  end

  context "when the site's policy is report-only" do
    let(:env_overrides) { { ActionDispatch::ContentSecurityPolicy::Request::POLICY_REPORT_ONLY => true } }
    let(:nonce) { report_only_csp[/script-src [^;]*'nonce-([^']+)'/, 1] }

    it { expect(nonce).to be_present }
    it { expect(csp).to be_nil }
    it { expect(report_only_csp).to eq(expected_header) }
    it { expect(meta_nonce).to eq(nonce) }
    it { expect(scripts.map { it["nonce"] }).to all(eq(nonce)) }
  end

  context "when the site has no policy" do
    let(:env_overrides) { { ActionDispatch::ContentSecurityPolicy::Request::POLICY => nil } }

    [ "/players/missing-player", "/broadcast/intro" ].each do |missing_path|
      context "with #{missing_path}" do
        let(:path) { missing_path }

        it { expect(response).to have_http_status(:not_found) }
        it { expect(document.at_css("main#site-main #error-page h1").text.strip).to eq(I18n.t("errors.404.title")) }
        it { expect(csp_headers).to be_empty }
      end
    end
  end
end
