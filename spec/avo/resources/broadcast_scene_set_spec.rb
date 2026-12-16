# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Resources::BroadcastSceneSet do
  subject(:resource) { described_class.new(record: scene_set, view: :show) }

  let_it_be(:scene_set) { create(:broadcast_scene_set, slug: "winter") }

  before { resource.detect_fields }

  let(:items) { resource.items }
  let(:field) { ->(id) { items.find { |f| f.id == id } } }

  it { expect(described_class.title).to eq(:name) }
  it { expect(described_class.default_view_type).to eq(:table) }
  it { expect(field.(:id)).to be_a(Avo::Fields::IdField) }
  it { expect(field.(:name)).to be_a(Avo::Fields::TextField) }
  it { expect([ field.(:name).required, field.(:name).sortable ]).to all(be_truthy) }
  it { expect(field.(:slug).help).to eq(I18n.t("avo.broadcast_scene_set.slug_hint")) }
  it { expect(field.(:theme)).to be_a(Avo::Fields::TextField) }
  it { expect([ field.(:theme).required, field.(:theme).sortable ]).to all(be_truthy) }
  it { expect(field.(:theme).help).to eq(I18n.t("avo.broadcast_scene_set.theme_hint")) }
  it { expect(field.(:competition_kind)).to be_a(Avo::Fields::SelectField) }
  it { expect(field.(:competition_kind).help).to eq(I18n.t("avo.broadcast_scene_set.competition_kind_hint")) }
  it { expect(field.(:competition)).to be_a(Avo::Fields::BelongsToField) }
  it { expect(field.(:competition).help).to eq(I18n.t("avo.broadcast_scene_set.competition_hint")) }
  it { expect(field.(:competition).required).to be(false) }
  it { expect(field.(:position)).to be_a(Avo::Fields::NumberField) }
  it { expect(field.(:overview).name).to eq(I18n.t("avo.broadcast_scene_set.overview")) }
  it { expect(field.(:overview).as_html).to be(true) }
  it { expect(field.(:scenes)).to be_a(Avo::Fields::HasManyField) }

  it "labels the kinds like the competitions do" do
    expect(field.(:competition_kind).options_for_select).to eq(Competition::KINDS.values.to_h { |kind| [ I18n.t("activerecord.attributes.competition.kinds.#{kind}"), kind ] })
  end

  it "finds a set by its slug or its id" do
    expect([ described_class.find_record("winter"), described_class.find_record(scene_set.id.to_s) ]).to eq([ scene_set, scene_set ])
  end
end
