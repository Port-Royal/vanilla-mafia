require "rails_helper"

RSpec.describe BroadcastSceneSet do
  describe "associations" do
    it { is_expected.to belong_to(:competition).optional }
    it { is_expected.to have_many(:scenes).class_name("BroadcastScene").dependent(:destroy).inverse_of(:broadcast_scene_set) }
  end

  describe "validations" do
    subject { create(:broadcast_scene_set) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:theme) }
    it { is_expected.to validate_uniqueness_of(:slug).ignoring_case_sensitivity }
    it { is_expected.to allow_value("winter-season", "set2", "a").for(:slug) }
    it { is_expected.not_to allow_value("winter season", "зима", "-winter", "winter-", "a--b", "a/b", "a_b").for(:slug) }
    it { is_expected.not_to allow_value("new", "edit").for(:slug) }
    it { is_expected.to allow_value(nil, *Competition::KINDS.values).for(:competition_kind) }
    it { is_expected.not_to allow_value("league").for(:competition_kind) }
  end

  describe "competition and kind" do
    let_it_be(:series) { create(:competition, :series) }

    let(:scene_set) { build(:broadcast_scene_set, competition: series, competition_kind:) }

    context "when the kind is the competition's" do
      let(:competition_kind) { "series" }

      it { expect(scene_set).to be_valid }
    end

    context "when no kind is chosen" do
      let(:competition_kind) { nil }

      it { expect(scene_set).to be_valid }
    end

    context "when the kind is another one" do
      let(:competition_kind) { "tournament" }

      it "reports the competition as not of that kind" do
        scene_set.valid?
        expect(scene_set.errors.details[:competition]).to eq([ { error: :kind_mismatch, kind: I18n.t("activerecord.attributes.competition.kinds.tournament") } ])
      end
    end

    context "when only a kind is chosen" do
      let(:scene_set) { build(:broadcast_scene_set, competition_kind: "tournament") }

      it { expect(scene_set).to be_valid }
    end
  end

  describe "#competition_kind" do
    let(:scene_set) { build(:broadcast_scene_set, competition_kind: "") }

    it "stores a blank choice as no kind" do
      expect(scene_set.competition_kind).to be_nil
    end
  end

  describe "#theme and #name" do
    let(:scene_set) { build(:broadcast_scene_set, name: "  Финал ", theme: " Зимний сезон  ") }

    it { expect([ scene_set.name, scene_set.theme ]).to eq([ "Финал", "Зимний сезон" ]) }
  end

  describe "slug" do
    context "when left blank" do
      let(:scene_set) { create(:broadcast_scene_set, name: "Зимний финал") }

      it { expect(scene_set.slug).to eq("zimniy-final") }
    end

    context "when given" do
      let(:scene_set) { create(:broadcast_scene_set, name: "Зимний финал", slug: "winter-final") }

      it { expect(scene_set.slug).to eq("winter-final") }
    end

    context "when typed with capitals and spaces around it" do
      let(:scene_set) { create(:broadcast_scene_set, slug: "  Winter-Final ") }

      it { expect(scene_set.slug).to eq("winter-final") }
    end

    context "when made in English" do
      let(:scene_set) { I18n.with_locale(:en) { create(:broadcast_scene_set, name: "Зимний финал") } }

      it { expect(scene_set.slug).to eq("zimniy-final") }
    end

    context "when the name has underscores" do
      let(:scene_set) { create(:broadcast_scene_set, name: "_Winter__final_") }

      it { expect(scene_set.slug).to eq("winter-final") }
    end

    context "when the name makes a reserved slug" do
      let(:scene_set) { create(:broadcast_scene_set, name: "New") }

      it { expect(scene_set.slug).to eq("new-scenes") }
    end

    context "when the name makes the other reserved slug" do
      let(:scene_set) { create(:broadcast_scene_set, name: "Edit") }

      it { expect(scene_set.slug).to eq("edit-scenes") }
    end

    context "when the name has no letters to make a slug of" do
      let(:scene_set) { create(:broadcast_scene_set, name: "!!!") }

      it { expect(scene_set.slug).to match(/\A[0-9a-f]{4}\z/) }
    end

    context "when the name is only underscores" do
      let(:scene_set) { create(:broadcast_scene_set, name: "___") }

      it { expect(scene_set.slug).to match(/\A[0-9a-f]{4}\z/) }
    end

    it "is used in the address" do
      expect(build(:broadcast_scene_set, slug: "winter").to_param).to eq("winter")
    end
  end

  describe ".by_theme_and_kind" do
    let_it_be(:summer_any) { create(:broadcast_scene_set, theme: "Лето", position: 0) }
    let_it_be(:winter_series) { create(:broadcast_scene_set, theme: "Зима", competition_kind: "series", position: 2) }
    let_it_be(:winter_any_late) { create(:broadcast_scene_set, theme: "Зима", position: 5) }
    let_it_be(:winter_season) { create(:broadcast_scene_set, theme: "Зима", competition_kind: "season", position: 9) }
    let_it_be(:winter_any_early) { create(:broadcast_scene_set, theme: "Зима", position: 1) }
    let_it_be(:winter_any_tied) { create(:broadcast_scene_set, theme: "Зима", position: 1) }

    let(:grouped) { described_class.by_theme_and_kind }

    it "groups by theme in alphabetical order" do
      expect(grouped.keys).to eq([ "Зима", "Лето" ])
    end

    it "puts any-kind sets first, then kinds in the order of competition kinds" do
      expect(grouped["Зима"].keys).to eq([ nil, "season", "series" ])
    end

    it "orders the sets of a group by position, then by creation" do
      expect(grouped["Зима"][nil]).to eq([ winter_any_early, winter_any_tied, winter_any_late ])
    end

    it "keeps every set" do
      expect(grouped.values.flat_map(&:values).flatten).to contain_exactly(
        summer_any, winter_series, winter_any_late, winter_season, winter_any_early, winter_any_tied
      )
    end
  end

  describe "#kind_label" do
    context "when a kind is chosen" do
      let(:scene_set) { build(:broadcast_scene_set, competition_kind: "series") }

      it { expect(scene_set.kind_label).to eq(I18n.t("activerecord.attributes.competition.kinds.series")) }
    end

    context "when no kind is chosen" do
      let(:scene_set) { build(:broadcast_scene_set) }

      it { expect(scene_set.kind_label).to eq(I18n.t("activerecord.attributes.broadcast_scene_set.any_kind")) }
    end
  end
end
