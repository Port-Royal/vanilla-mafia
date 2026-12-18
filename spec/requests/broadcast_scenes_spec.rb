require "rails_helper"

RSpec.describe "Broadcast scenes" do
  let_it_be(:fallback) { create(:broadcast_style, :fallback, name: "Классика", fixtures: %w[classic/soon.html classic/night.html classic/logo.png]) }
  let_it_be(:winter) { create(:broadcast_style, name: "Зима", slug: "zima", fixtures: %w[winter/soon.html winter/snow.js]) }

  let(:body) { response.body }
  let(:csp) { response.headers["Content-Security-Policy"] }

  # OBS shows whatever a missing scene answers: the site's 404 page, as production renders it, rather than an empty body
  # that leaves the browser to draw its own error.
  shared_examples "the site's not found page" do
    around do |example|
      env = Rails.application.env_config
      original_show = env["action_dispatch.show_exceptions"]
      original_local = env["action_dispatch.show_detailed_exceptions"]
      env["action_dispatch.show_exceptions"] = :all
      env["action_dispatch.show_detailed_exceptions"] = false
      example.run
    ensure
      env["action_dispatch.show_exceptions"] = original_show
      env["action_dispatch.show_detailed_exceptions"] = original_local
    end

    before { get path }

    it { expect(response).to have_http_status(:not_found) }
    it { expect(response.media_type).to eq("text/html") }
    it { expect(response.parsed_body.at_css("main#site-main #error-page h1").text).to eq(I18n.t("errors.404.title")) }

    it "renders it as a page of the site, outside the scene sandbox" do
      expect(csp.to_s).not_to include("sandbox")
    end
  end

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
      it_behaves_like "the site's not found page" do
        let(:path) { broadcast_scene_path("intro") }
      end
    end

    context "when a new page is uploaded" do
      before do
        BroadcastStyle.find(fallback.id).files.attach(io: StringIO.new("<p>Intro</p>"), filename: "intro.html")
        get broadcast_scene_path("intro")
      end

      it { expect(body).to start_with('<base href="/broadcast/tables/1/styles/klassika/files/"><p>Intro</p>') }
    end

    context "without any style" do
      before { BroadcastStyle.update_all(fallback: false) }

      it_behaves_like "the site's not found page" do
        let(:path) { broadcast_scene_path("soon") }
      end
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
    context "with a scene of the style" do
      before { get broadcast_table_scene_path(3, "soon") }

      it { expect(body).to include('<base href="/broadcast/tables/3/styles/klassika/files/">') }
      it { expect(body).to include(%(startLiveReload({"url":"/broadcast/tables/3/state.json","version":"#{BroadcastTable.new(3).version}"}))) }
      it { expect(csp).to eq(BroadcastSandbox::POLICY) }
    end

    context "when neither style has the scene" do
      it_behaves_like "the site's not found page" do
        let(:path) { broadcast_table_scene_path(3, "intro") }
      end
    end
  end

  describe "addresses that are not scenes" do
    context "with table 0" do
      before { get "/broadcast/tables/0/soon" }

      it { expect(response).to have_http_status(:not_found) }
    end

    context "with a dot in the name" do
      before { get "/broadcast/soon.html" }

      it { expect(response).to have_http_status(:not_found) }
    end
  end

  # The scene's own poll of state.json comes from a sandbox, without the cookies of whoever opened it. A version that
  # followed the viewer's language or time zone would never match the poll, and the scene would reload forever.
  describe "a scene opened by someone with preferences of their own" do
    let_it_be(:season) { create(:competition, :season, name: "Сезон 6") }
    let_it_be(:series) { create(:competition, :series, name: "Серия 1", parent: season) }
    let_it_be(:settings) { create(:broadcast_setting, competition: series) }
    let_it_be(:admin) { create(:user, :admin, locale: "en", datetime_format: "us_12h") }

    let(:versions) { [] }

    before do
      # Already the next day in Kiritimati.
      travel_to Time.utc(2026, 12, 16, 20)
      sign_in admin
      cookies[:tz] = "Pacific/Kiritimati"
      get root_path
      get broadcast_scene_path("soon")
      versions << body[/"version":"(\h{64})"/, 1]
      sign_out admin
      cookies.delete(:tz)
      get broadcast_state_path(1)
      versions << response.parsed_body["version"]
    end

    it "embeds the version the scene's poll gets" do
      expect(versions.first).to eq(versions.last)
    end

    it { expect(versions.first).to eq(I18n.with_locale(:ru) { Time.use_zone("UTC") { BroadcastTable.new(1).version } }) }
  end
end
