require "rails_helper"

RSpec.describe "Admin::BroadcastSceneSets" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:editor) { create(:user, :editor) }
  let_it_be(:regular_user) { create(:user) }
  let_it_be(:series) { create(:competition, :series, name: "Серия 2") }
  let_it_be(:season) { create(:competition, :season, name: "Сезон 7") }
  let_it_be(:scene_set) { create(:broadcast_scene_set, name: "Зимний финал", slug: "winter", theme: "Зима", competition_kind: "series", competition: series) }
  let_it_be(:break_scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Перерыв", slug: "break", position: 2) }
  let_it_be(:intro_scene) { create(:broadcast_scene, broadcast_scene_set: scene_set, name: "Заставка", slug: "intro", position: 1) }

  let(:page) { response.parsed_body }

  shared_examples "an admin-only page" do
    context "when user is editor" do
      before { sign_in editor }

      it "returns not found" do
        make_request
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when user is regular user" do
      before { sign_in regular_user }

      it "returns not found" do
        make_request
        expect(response).to have_http_status(:not_found)
      end
    end

    context "when not signed in" do
      it "redirects to sign in" do
        make_request
        expect(response).to redirect_to(new_user_session_path)
      end
    end
  end

  describe "GET /admin/broadcast" do
    define_method(:make_request) { get admin_broadcast_scene_sets_path }

    it_behaves_like "an admin-only page"

    context "when user is admin" do
      let_it_be(:summer_any) { create(:broadcast_scene_set, name: "Летний", theme: "Лето") }
      let_it_be(:winter_any) { create(:broadcast_scene_set, name: "Зимний общий", theme: "Зима") }

      let(:themes) { page.css("[data-theme]").map { |section| section["data-theme"] } }
      let(:winter) { page.at_css("[data-theme='Зима']") }

      before do
        sign_in admin
        make_request
      end

      it { expect(response).to have_http_status(:ok) }
      it { expect(themes).to eq([ "Зима", "Лето" ]) }

      it "groups a theme's sets by competition kind, any kind first" do
        expect(winter.css("[data-kind]").map { |group| group["data-kind"] }).to eq([ "", "series" ])
      end

      it "names each kind group" do
        expect(winter.css("[data-kind] h3").map { |heading| heading.text.strip })
          .to eq([ BroadcastSceneSet.human_attribute_name(:any_kind), I18n.t("activerecord.attributes.competition.kinds.series") ])
      end

      it "links each set to its overview" do
        expect(winter.at_css("[data-kind='series'] a[href='#{admin_broadcast_scene_set_path(scene_set)}']").text.strip).to eq("Зимний финал")
      end

      it "shows the bound competition and the number of scenes" do
        expect(winter.at_css("[data-kind='series'] tbody tr").text).to include("Серия 2", "2")
      end

      it "links to the sets in the admin" do
        expect(page.at_css("a[href='/avo/resources/broadcast_scene_sets']")).to be_present
      end
    end

    context "with many sets" do
      define_method(:query_count) { queries_during { make_request }.size }

      before { sign_in admin }

      it "loads their competitions and scenes up front" do
        baseline = query_count
        create_list(:broadcast_scene_set, 2, theme: "Зима") do |set|
          set.update!(competition: create(:competition))
          create(:broadcast_scene, broadcast_scene_set: set)
        end
        expect(query_count).to eq(baseline)
      end
    end

    context "when there are no sets" do
      before do
        BroadcastSceneSet.destroy_all
        sign_in admin
        make_request
      end

      it { expect(page.text).to include(I18n.t("admin_broadcast.index.empty")) }
    end
  end

  describe "GET /admin/broadcast/:slug" do
    define_method(:make_request) { get admin_broadcast_scene_set_path(scene_set) }

    it_behaves_like "an admin-only page"

    context "when user is admin" do
      let(:scenes) { page.css("[data-scene]") }
      let(:frames) { page.css("iframe.broadcast-preview-frame") }

      before do
        sign_in admin
        make_request
      end

      it { expect(response).to have_http_status(:ok) }
      it { expect(page.at_css("h1").text).to include("Зимний финал") }
      it { expect(scenes.map { |scene| scene["data-scene"] }).to eq(%w[intro break]) }
      it { expect(frames.pluck("src")).to eq([ broadcast_scene_path("winter", "intro"), broadcast_scene_path("winter", "break") ]) }
      it { expect(page.css("input[readonly]").pluck("value")).to eq([ broadcast_scene_url("winter", "intro"), broadcast_scene_url("winter", "break") ]) }
      it { expect(page.at_css("a[href='/avo/resources/broadcast_scene_sets/winter']")).to be_present }
      it { expect(page.at_css("a[href='/avo/resources/broadcast_scenes/#{intro_scene.id}']")).to be_present }
      it { expect(page.at_css("a[href='#{admin_broadcast_scene_sets_path}']")).to be_present }
      it { expect(page.text).to include("Серия 2") }

      it "offers the competitions of the set's kind to preview with" do
        expect(page.css("form[method='get'] select[name='competition'] option").map { |option| option["value"] }).to eq([ "", series.slug ])
      end
    end

    context "when the set is for any kind" do
      let_it_be(:themed) { create(:broadcast_scene_set, slug: "themed") }

      before do
        sign_in admin
        get admin_broadcast_scene_set_path(themed)
      end

      it "offers every competition" do
        expect(page.css("select[name='competition'] option").map { |option| option["value"] }).to eq([ "", series.slug, season.slug ])
      end
    end

    context "with a competition to preview" do
      let_it_be(:other_series) { create(:competition, :series, name: "Серия 3") }

      before do
        sign_in admin
        get admin_broadcast_scene_set_path(scene_set, competition: other_series.slug)
      end

      it "previews and links the scenes with that competition" do
        expect(page.css("iframe.broadcast-preview-frame").pluck("src").first).to eq(broadcast_scene_path("winter", "intro", competition: other_series.slug))
      end

      it { expect(page.css("input[readonly]").pluck("value").first).to eq(broadcast_scene_url("winter", "intro", competition: other_series.slug)) }
    end

    context "with an empty competition to preview" do
      before do
        sign_in admin
        get admin_broadcast_scene_set_path(scene_set, competition: "")
      end

      it { expect(page.css("iframe.broadcast-preview-frame").pluck("src").first).to eq(broadcast_scene_path("winter", "intro")) }
    end

    context "when the set has no scenes" do
      let_it_be(:empty_set) { create(:broadcast_scene_set, slug: "empty") }

      before do
        sign_in admin
        get admin_broadcast_scene_set_path(empty_set)
      end

      it { expect(page.text).to include(I18n.t("admin_broadcast.show.empty")) }
    end

    context "with an unknown set" do
      before do
        sign_in admin
        get admin_broadcast_scene_set_path("missing")
      end

      it { expect(response).to have_http_status(:not_found) }
    end
  end
end
