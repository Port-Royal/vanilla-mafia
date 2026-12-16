require "rails_helper"

RSpec.describe "Admin::BroadcastSettings" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:editor) { create(:user, :editor) }
  let_it_be(:regular_user) { create(:user) }
  let_it_be(:classic) { create(:broadcast_style, :fallback, name: "Классика", slug: "klassika", position: 1, fixtures: %w[classic/soon.html classic/night.html]) }
  let_it_be(:winter) { create(:broadcast_style, name: "Зима", slug: "zima", position: 2, fixtures: %w[winter/soon.html]) }
  let_it_be(:series) { create(:competition, :series, name: "Серия 1") }

  let(:page) { response.parsed_body }

  describe "GET /admin/broadcast" do
    context "when the user is an admin" do
      before do
        sign_in admin
        get admin_broadcast_settings_path
      end

      it { expect(response).to have_http_status(:ok) }

      it "offers every style by position" do
        expect(page.css("#broadcast-styles button").map { |button| button.text.squish })
          .to eq([ "Классика · #{I18n.t('admin_broadcast.show.active')} · #{I18n.t('admin_broadcast.show.fallback')}", "Зима" ])
      end

      it "marks the style on air" do
        expect(page.at_css("#broadcast-styles [aria-current='true']").text).to include("Классика")
      end

      it "previews every scene of the style on air and its fallback" do
        expect(page.css("[data-scene]").map { |card| card["data-scene"] }).to eq(%w[night soon])
      end

      it "frames each scene from its table 1 address in a sandbox" do
        expect(page.css("[data-scene] iframe").map { |frame| [ frame["src"], frame["sandbox"] ] })
          .to eq([ [ "/broadcast/night", "allow-scripts" ], [ "/broadcast/soon", "allow-scripts" ] ])
      end

      it "gives the OBS link of each scene" do
        expect(page.css("[data-scene] input[readonly]").map { |input| input["value"] })
          .to eq(%w[http://www.example.com/broadcast/night http://www.example.com/broadcast/soon])
      end

      it "explains the address of another table" do
        expect(page.at_css("#broadcast-scenes").text).to include("http://www.example.com/broadcast/tables/2/soon")
      end

      it "lists the competitions to fall back on" do
        expect(page.css("select[name='broadcast_setting[competition_id]'] option").map(&:text)).to include("Серия 1")
      end

      it "links to the styles in the admin" do
        expect(page.at_css("a[href='/avo/resources/broadcast_styles']")).to be_present
      end
    end

    context "when the settings are saved" do
      let_it_be(:settings) { create(:broadcast_setting, active_style: winter, club_name: "ЧиМафия") }

      before do
        sign_in admin
        get admin_broadcast_settings_path
      end

      it { expect(page.at_css("#broadcast-styles [aria-current='true']").text).to include("Зима") }
      it { expect(page.at_css("input[name='broadcast_setting[club_name]']")["value"]).to eq("ЧиМафия") }
      it { expect(page.css("[data-scene]").map { |card| card["data-scene"] }).to eq(%w[night soon]) }
    end

    context "without styles" do
      before do
        BroadcastStyle.delete_all
        sign_in admin
        get admin_broadcast_settings_path
      end

      it { expect(page.at_css("#broadcast-styles").text).to include(I18n.t("admin_broadcast.show.styles_empty")) }
      it { expect(page.css("[data-scene]")).to be_empty }
    end

    context "when the page is opened before anything is saved" do
      before do
        sign_in admin
        get admin_broadcast_settings_path
      end

      it { expect(BroadcastSetting.count).to eq(0) }
    end

    context "when the user is an editor" do
      before do
        sign_in editor
        get admin_broadcast_settings_path
      end

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when the user is a regular user" do
      before do
        sign_in regular_user
        get admin_broadcast_settings_path
      end

      it { expect(response).to have_http_status(:not_found) }
    end

    context "when not signed in" do
      before { get admin_broadcast_settings_path }

      it { expect(response).to redirect_to(new_user_session_path) }
    end
  end

  describe "PATCH /admin/broadcast" do
    let(:params) do
      {
        broadcast_setting: {
          active_style_id: winter.id, competition_id: series.id, start_time: "16:40", club_name: "ЧиМафия", city: "Чиангмай",
          telegram: "@ru_chimafia", season_line: "Сезон 6 · «Зимний»",
          logo: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/broadcast/qr.png"), "image/png")
        }
      }
    end

    context "when the user is an admin" do
      before do
        sign_in admin
        patch admin_broadcast_settings_path, params:
      end

      it { expect(response).to redirect_to(admin_broadcast_settings_path) }
      it { expect(flash[:notice]).to eq(I18n.t("admin_broadcast.update.success")) }

      it "saves the settings in the one row" do
        expect(BroadcastSetting.sole).to have_attributes(
          active_style: winter, competition: series, start_time: "16:40", club_name: "ЧиМафия", city: "Чиангмай",
          telegram: "@ru_chimafia", season_line: "Сезон 6 · «Зимний»"
        )
      end

      it { expect(BroadcastSetting.sole.logo).to be_attached }
    end

    context "when only the style is switched" do
      let_it_be(:settings) { create(:broadcast_setting, club_name: "ЧиМафия") }

      before do
        sign_in admin
        patch admin_broadcast_settings_path, params: { broadcast_setting: { active_style_id: winter.id } }
      end

      it { expect(settings.reload).to have_attributes(active_style: winter, club_name: "ЧиМафия") }
    end

    context "with a logo that is not an image" do
      let(:params) do
        { broadcast_setting: { logo: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/broadcast/winter/fake.png"), "image/png") } }
      end

      before do
        sign_in admin
        patch admin_broadcast_settings_path, params:
      end

      it { expect(response).to have_http_status(:unprocessable_content) }
      it { expect(page.at_css("#broadcast-settings-errors").text).to include(I18n.t("errors.messages.content_type")) }

      it "keeps the blank row it wrote first, without the logo" do
        expect(BroadcastSetting.sole.logo).not_to be_attached
      end
    end

    # Two first saves at once both write to the one row the database allows.
    context "when the first settings are saved" do
      before do
        allow(BroadcastSetting).to receive(:instance).and_call_original
        sign_in admin
        patch admin_broadcast_settings_path, params: { broadcast_setting: { city: "Бангкок" } }
      end

      it { expect(BroadcastSetting).to have_received(:instance) }
      it { expect(BroadcastSetting.sole.city).to eq("Бангкок") }
    end

    context "with a Telegram code" do
      before do
        sign_in admin
        patch admin_broadcast_settings_path, params: { broadcast_setting: { telegram_qr: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/broadcast/qr.png"), "image/png") } }
      end

      it { expect(BroadcastSetting.sole.telegram_qr).to be_attached }
    end

    context "when both images are removed" do
      let_it_be(:settings) { create(:broadcast_setting) }

      before do
        %i[logo telegram_qr].each { |name| settings.public_send(name).attach(io: Rails.root.join("spec/fixtures/files/broadcast/qr.png").open, filename: "qr.png") }
        sign_in admin
        patch admin_broadcast_settings_path, params: { broadcast_setting: { remove_logo: "1", remove_telegram_qr: "1" } }
        perform_enqueued_jobs
      end

      it { expect([ settings.reload.logo.attached?, settings.telegram_qr.attached? ]).to eq([ false, false ]) }
    end

    context "with a style switch that fails to save" do
      let(:params) do
        { broadcast_setting: { active_style_id: winter.id, logo: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/broadcast/winter/fake.png"), "image/png") } }
      end

      before do
        winter.files.attach(io: StringIO.new("<p>snow</p>"), filename: "snow.html", content_type: "text/html")
        sign_in admin
        patch admin_broadcast_settings_path, params:
      end

      it "previews the scenes on air" do
        expect(page.css("[data-scene]").map { |card| card["data-scene"] }).to eq(classic.scene_names)
      end
    end

    context "with a parameter that is not a setting" do
      let_it_be(:settings) { create(:broadcast_setting) }

      before do
        sign_in admin
        patch admin_broadcast_settings_path, params: { broadcast_setting: { city: "Бангкок", id: 999 } }
      end

      it { expect(settings.reload).to have_attributes(id: settings.id, city: "Бангкок") }
    end

    context "when the user is an editor" do
      before do
        sign_in editor
        patch admin_broadcast_settings_path, params:
      end

      it { expect(response).to have_http_status(:not_found) }
      it { expect(BroadcastSetting.count).to eq(0) }
    end

    context "when not signed in" do
      before { patch admin_broadcast_settings_path, params: }

      it { expect(response).to redirect_to(new_user_session_path) }
    end
  end
end
