require "rails_helper"

RSpec.describe "Broadcast scenes" do
  let_it_be(:season) { create(:competition, :season, name: "Сезон 7") }
  let_it_be(:series) { create(:competition, :series, name: "Серия 2", parent: season) }
  let_it_be(:other_series) { create(:competition, :series, name: "Серия 3", parent: season) }
  let_it_be(:scene_set) { create(:broadcast_scene_set, name: "Зима", slug: "winter", competition: series) }
  let_it_be(:scene) do
    create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Перерыв", slug: "break",
                             title: "{root}", subtitle: "{stage} · {unknown}", body: "Судьи:\n{judges}\n\nСкоро вернёмся")
  end

  let(:page) { response.parsed_body }
  let(:canvas) { page.at_css("#broadcast-scene") }

  describe "GET /broadcast/:set_slug/:scene_slug" do
    context "with the set's competition" do
      before do
        create(:game, competition: series, judge: "Анна")
        get broadcast_scene_path("winter", "break")
      end

      it { expect(response).to have_http_status(:ok) }
      it { expect(canvas.at_css(".broadcast-scene-title").text).to eq("Сезон 7") }
      it { expect(canvas.at_css(".broadcast-scene-subtitle").text).to eq("Серия 2 · {unknown}") }
      it { expect(canvas.css(".broadcast-scene-body p").map { |p| p.inner_html.strip }).to eq([ "Судьи:\n<br>Анна", "Скоро вернёмся" ]) }
      it { expect(page.at_css("body")["class"]).to eq("bg-transparent") }
      it { expect(canvas.at_css(".broadcast-scene-background")).to be_nil }
    end

    context "with another competition in the address" do
      before { get broadcast_scene_path("winter", "break", competition: other_series.slug) }

      it { expect(canvas.at_css(".broadcast-scene-subtitle").text).to eq("Серия 3 · {unknown}") }
    end

    context "with an empty competition in the address" do
      before { get broadcast_scene_path("winter", "break", competition: "") }

      it { expect(canvas.at_css(".broadcast-scene-subtitle").text).to eq("Серия 2 · {unknown}") }
    end

    context "with an unknown competition in the address" do
      before { get broadcast_scene_path("winter", "break", competition: "missing") }

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when the set has no competition" do
      let_it_be(:themed) { create(:broadcast_scene_set, slug: "themed") }
      let_it_be(:themed_scene) { create(:broadcast_scene, broadcast_scene_set: themed, slug: "intro", title: "Турнир {competition}") }

      context "without a competition in the address" do
        before { get broadcast_scene_path("themed", "intro") }

        it { expect(canvas.at_css(".broadcast-scene-title").text).to eq("Турнир ") }
      end

      context "with a competition in the address" do
        before { get broadcast_scene_path("themed", "intro", competition: series.slug) }

        it { expect(canvas.at_css(".broadcast-scene-title").text).to eq("Турнир Серия 2") }
      end
    end

    context "with empty texts" do
      let_it_be(:blank_scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, slug: "blank") }

      before { get broadcast_scene_path("winter", "blank") }

      it { expect(canvas.css(".broadcast-scene-title, .broadcast-scene-subtitle, .broadcast-scene-body")).to be_empty }
    end

    context "with HTML in the texts and in the competition name" do
      let_it_be(:tagged) { create(:competition, :series, name: "<i>Серия</i>") }
      let_it_be(:html_scene) do
        create(:broadcast_scene, broadcast_scene_set: scene_set, slug: "html",
                                 title: "<script>alert(1)</script>", subtitle: "<b>{competition}</b>", body: "<img src=x onerror=alert(1)>")
      end

      before { get broadcast_scene_path("winter", "html", competition: tagged.slug) }

      it { expect(canvas.css("script, b, i, img")).to be_empty }
      it { expect(canvas.at_css(".broadcast-scene-title").text).to eq("<script>alert(1)</script>") }
      it { expect(canvas.at_css(".broadcast-scene-subtitle").text).to eq("<b><i>Серия</i></b>") }
      it { expect(canvas.at_css(".broadcast-scene-body").text.strip).to eq("<img src=x onerror=alert(1)>") }
    end

    context "with a background" do
      before do
        scene.background.attach(io: StringIO.new("png"), filename: "winter.png", content_type: "image/png")
        get broadcast_scene_path("winter", "break")
      end

      after { scene.background.purge }

      it { expect(canvas.at_css("img.broadcast-scene-background")["src"]).to include("winter.png") }
    end

    context "with an unknown set" do
      before { get broadcast_scene_path("missing", "break") }

      it { expect(response).to have_http_status(:not_found) }
    end

    context "with an unknown scene" do
      before { get broadcast_scene_path("winter", "missing") }

      it { expect(response).to have_http_status(:not_found) }
    end

    context "with a scene of another set" do
      let_it_be(:other_set) { create(:broadcast_scene_set, slug: "summer") }
      let_it_be(:other_scene) { create(:broadcast_scene, broadcast_scene_set: other_set, slug: "intro") }

      before { get broadcast_scene_path("winter", "intro") }

      it { expect(response).to have_http_status(:not_found) }
    end

    describe "Content-Security-Policy" do
      let(:csp) { response.headers["Content-Security-Policy"] }

      before { get broadcast_scene_path("winter", "break") }

      it "lets the site's own pages frame the scene for the preview" do
        expect(csp).to include("frame-ancestors 'self'")
      end

      it "keeps the rest of the policy" do
        expect(csp).to include("default-src 'self'", "object-src 'none'")
      end
    end

    describe "other pages" do
      before { get root_path }

      it { expect(response.headers["Content-Security-Policy"]).to include("frame-ancestors 'none'") }
    end
  end
end
