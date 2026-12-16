require "rails_helper"

RSpec.describe "Admin broadcast scenes CRUD" do
  let_it_be(:admin) { create(:user, :admin) }
  let_it_be(:series) { create(:competition, :series, name: "Серия 2") }

  before { sign_in_as_admin(admin) }

  describe "create a set" do
    let(:created) { BroadcastSceneSet.find_by(name: "Зимний финал") }

    before do
      visit "/avo/resources/broadcast_scene_sets/new"
      fill_in BroadcastSceneSet.human_attribute_name(:name), with: "Зимний финал"
      fill_in BroadcastSceneSet.human_attribute_name(:theme), with: "Зима"
      select I18n.t("activerecord.attributes.competition.kinds.series"), from: BroadcastSceneSet.human_attribute_name(:competition_kind)
      select "Серия 2", from: BroadcastSceneSet.human_attribute_name(:competition)
      click_on "Сохранить"
    end

    it { expect(created).to have_attributes(slug: "zimniy-final", theme: "Зима", competition_kind: "series", competition: series) }
  end

  describe "create a set of a kind its competition is not" do
    before do
      visit "/avo/resources/broadcast_scene_sets/new"
      fill_in BroadcastSceneSet.human_attribute_name(:name), with: "Турнирный"
      fill_in BroadcastSceneSet.human_attribute_name(:theme), with: "Зима"
      select I18n.t("activerecord.attributes.competition.kinds.tournament"), from: BroadcastSceneSet.human_attribute_name(:competition_kind)
      select "Серия 2", from: BroadcastSceneSet.human_attribute_name(:competition)
      click_on "Сохранить"
    end

    it { expect(BroadcastSceneSet.count).to eq(0) }
  end

  describe "add a scene to a set" do
    let_it_be(:scene_set) { create(:broadcast_scene_set, name: "Зима") }

    let(:created) { scene_set.scenes.sole }

    before do
      visit "/avo/resources/broadcast_scenes/new"
      select "Зима", from: BroadcastScene.human_attribute_name(:broadcast_scene_set)
      fill_in BroadcastScene.human_attribute_name(:name), with: "Перерыв"
      fill_in BroadcastScene.human_attribute_name(:title), with: "{competition}"
      fill_in BroadcastScene.human_attribute_name(:body), with: "Судьи:\n{judges}"
      attach_file BroadcastScene.human_attribute_name(:background), Rails.root.join("spec/fixtures/files/selfie.jpg")
      click_on "Сохранить"
    end

    it { expect(created).to have_attributes(name: "Перерыв", slug: "pereryv", position: 1, title: "{competition}", body: "Судьи:\n{judges}") }
    it { expect(created.background).to be_attached }
  end
end
