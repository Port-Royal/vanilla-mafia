require "rails_helper"

RSpec.describe "Admin broadcast styles" do
  let_it_be(:admin) { create(:user, :admin) }

  let(:fixture) { ->(path) { Rails.root.join("spec/fixtures/files/broadcast", path) } }

  before { sign_in_as_admin(admin) }

  describe "create a style from the scene folder" do
    let(:created) { BroadcastStyle.find_by(name: "Зима") }

    before do
      visit "/avo/resources/broadcast_styles/new"
      fill_in BroadcastStyle.human_attribute_name(:name), with: "Зима"
      check BroadcastStyle.human_attribute_name(:fallback)
      attach_file BroadcastStyle.human_attribute_name(:files), [ fixture.("winter/soon.html"), fixture.("winter/snow.js") ]
      click_on "Сохранить"
    end

    it { expect(created).to have_attributes(slug: "zima", fallback: true) }
    it { expect(created.scene_names).to eq(%w[soon]) }
    it { expect(created.files.map { |file| file.filename.to_s }).to contain_exactly("soon.html", "snow.js") }
  end

  describe "upload an edited scene again" do
    let_it_be(:style) { create(:broadcast_style, slug: "zima", fixtures: %w[classic/soon.html classic/night.html]) }

    before do
      visit "/avo/resources/broadcast_styles/zima/edit"
      attach_file BroadcastStyle.human_attribute_name(:files), [ fixture.("winter/soon.html") ]
      click_on "Сохранить"
    end

    it "replaces the file of that name" do
      expect(style.reload.files.map { |file| [ file.filename.to_s, file.download.include?("Winter soon") ] })
        .to contain_exactly([ "night.html", false ], [ "soon.html", true ])
    end
  end

  describe "upload a file the scenes cannot use" do
    let_it_be(:style) { create(:broadcast_style, slug: "zima") }

    before do
      visit "/avo/resources/broadcast_styles/zima/edit"
      attach_file BroadcastStyle.human_attribute_name(:files), [ fixture.("winter/fake.png") ]
      click_on "Сохранить"
    end

    it { expect(page).to have_content(I18n.t("activerecord.errors.models.broadcast_style.attributes.files.content_type", name: "fake.png")) }
    it { expect(style.reload.files).to be_empty }
  end

  describe "switch the style on the broadcast page" do
    let_it_be(:classic) { create(:broadcast_style, :fallback, name: "Классика", position: 1, fixtures: %w[classic/soon.html]) }
    let_it_be(:winter) { create(:broadcast_style, name: "Зима", position: 2, fixtures: %w[winter/soon.html]) }

    before do
      visit "/admin/broadcast"
      click_on "Зима"
    end

    it { expect(BroadcastSetting.sole.active_style).to eq(winter) }
    it { expect(page).to have_content(I18n.t("admin_broadcast.update.success")) }
    it { expect(page).to have_css("#broadcast-styles [aria-current='true']", text: "Зима") }
  end

  describe "fill the scene data" do
    before do
      visit "/admin/broadcast"
      fill_in BroadcastSetting.human_attribute_name(:club_name), with: "ЧиМафия"
      fill_in BroadcastSetting.human_attribute_name(:start_time), with: "16:40"
      attach_file BroadcastSetting.human_attribute_name(:telegram_qr), fixture.("qr.png")
      click_on I18n.t("admin_broadcast.show.save")
    end

    it { expect(BroadcastSetting.sole).to have_attributes(club_name: "ЧиМафия", start_time: "16:40") }
    it { expect(BroadcastSetting.sole.telegram_qr).to be_attached }
  end
end
