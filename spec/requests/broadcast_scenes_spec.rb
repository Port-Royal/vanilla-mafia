require "rails_helper"

RSpec.describe "Broadcast scenes" do
  let_it_be(:fallback) { create(:broadcast_style, :fallback, name: "Классика", fixtures: %w[classic/soon.html classic/night.html classic/logo.png]) }
  let_it_be(:winter) { create(:broadcast_style, name: "Зима", slug: "zima", fixtures: %w[winter/soon.html winter/snow.js]) }

  let(:body) { response.body }
  let(:csp) { response.headers["Content-Security-Policy"] }

  describe "GET /broadcast/:scene" do
    context "with the style switched to winter" do
      let_it_be(:settings) { create(:broadcast_setting, active_style: winter) }

      before { get broadcast_scene_path("soon") }

      it { expect(response).to have_http_status(:ok) }
      it { expect(response.media_type).to eq("text/html") }
      it { expect(response.charset).to eq("utf-8") }
      it { expect(body).to include("Winter soon") }
      it { expect(body).to include('<base href="/broadcast/tables/1/styles/zima/files/">') }
      it { expect(body).to include(%(startLiveReload({"url":"/broadcast/tables/1/state.json","version":"#{BroadcastTable.new(1).version}"}))) }
      it { expect(response.headers["Cache-Control"]).to eq("no-store") }
    end

    context "when the winter style lacks the scene" do
      let_it_be(:settings) { create(:broadcast_setting, active_style: winter) }

      before { get broadcast_scene_path("night") }

      it "serves the default style's page" do
        expect(body).to include("Classic night")
      end

      it "still resolves its files through the chosen style" do
        expect(body).to include('<base href="/broadcast/tables/1/styles/zima/files/">')
      end
    end

    context "when no style is chosen" do
      before { get broadcast_scene_path("soon") }

      it { expect(body).to include("Classic soon", '<base href="/broadcast/tables/1/styles/klassika/files/">') }
    end

    context "when neither style has the scene" do
      before { get broadcast_scene_path("intro") }

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when a new page is uploaded" do
      before do
        BroadcastStyle.find(fallback.id).files.attach(io: StringIO.new("<p>Intro</p>"), filename: "intro.html")
        get broadcast_scene_path("intro")
      end

      it { expect(body).to start_with('<base href="/broadcast/tables/1/styles/klassika/files/"><p>Intro</p>') }
    end

    context "without any style" do
      before do
        BroadcastStyle.update_all(fallback: false)
        get broadcast_scene_path("soon")
      end

      it { expect(response).to have_http_status(:not_found) }
    end

    describe "the sandbox" do
      before { get broadcast_scene_path("soon") }

      it "keeps the page's scripts away from the site's cookies and pages" do
        expect(csp).to start_with("sandbox allow-scripts;")
      end

      it "lets the page's own inline scripts and styles run" do
        expect(csp).to include("script-src 'self' 'unsafe-inline';", "style-src 'self' 'unsafe-inline';")
      end

      it "gives the inline scripts no nonce, which would switch unsafe-inline off" do
        expect(csp).not_to include("nonce")
      end

      it "lets the admin page frame the scene" do
        expect(csp).to include("frame-ancestors 'self'")
      end

      it "loads everything else from the site only" do
        expect(csp).to eq(
          "sandbox allow-scripts; default-src 'self'; script-src 'self' 'unsafe-inline'; " \
          "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; " \
          "media-src 'self' data: blob:; connect-src 'self'; object-src 'none'; base-uri 'self'; form-action 'none'; " \
          "frame-ancestors 'self'"
        )
      end

      it { expect(csp).to eq(BroadcastSandbox::POLICY) }
      it { expect(response.headers["X-Content-Type-Options"]).to eq("nosniff") }
      it { expect(response.headers["Content-Disposition"]).to start_with("inline") }
    end

    describe "the policy of every other page" do
      before { get overlay_path }

      it { expect(csp).to include("frame-ancestors 'none'") }
      it { expect(csp).not_to include("sandbox") }
    end
  end

  describe "GET /broadcast/tables/:number/:scene" do
    before { get broadcast_table_scene_path(3, "soon") }

    it { expect(body).to include('<base href="/broadcast/tables/3/styles/klassika/files/">') }
    it { expect(body).to include(%(startLiveReload({"url":"/broadcast/tables/3/state.json","version":"#{BroadcastTable.new(3).version}"}))) }
    it { expect(csp).to eq(BroadcastSandbox::POLICY) }
  end

  describe "addresses that are not scenes" do
    it "refuses table 0" do
      get "/broadcast/tables/0/soon"
      expect(response).to have_http_status(:not_found)
    end

    it "refuses a name with a dot" do
      get "/broadcast/soon.html"
      expect(response).to have_http_status(:not_found)
    end
  end
end
