# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Resources::BroadcastScene do
  subject(:resource) { described_class.new(record: scene, view: :show) }

  let_it_be(:scene) { create(:broadcast_scene) }

  before { resource.detect_fields }

  let(:items) { resource.items }
  let(:field) { ->(id) { items.find { |f| f.id == id } } }

  it { expect(described_class.title).to eq(:name) }
  it { expect(described_class.visible_on_sidebar).to be(false) }
  it { expect(field.(:id)).to be_a(Avo::Fields::IdField) }
  it { expect(field.(:broadcast_scene_set)).to be_a(Avo::Fields::BelongsToField) }
  it { expect(field.(:name)).to be_a(Avo::Fields::TextField) }
  it { expect(field.(:name).required).to be(true) }
  it { expect(field.(:slug).help).to eq(I18n.t("avo.broadcast_scene.slug_hint")) }
  it { expect(field.(:position)).to be_a(Avo::Fields::NumberField) }
  it { expect(field.(:position).sortable).to be_truthy }
  it { expect(field.(:position).help).to eq(I18n.t("avo.broadcast_scene.position_hint")) }
  it { expect(field.(:title)).to be_an_instance_of(Avo::Fields::TextField) }
  it { expect(field.(:title).help).to eq(I18n.t("avo.broadcast_scene.text_hint")) }
  it { expect(field.(:subtitle)).to be_an_instance_of(Avo::Fields::TextField) }
  it { expect(field.(:body)).to be_a(Avo::Fields::TextareaField) }
  it { expect(field.(:background)).to be_a(Avo::Fields::FileField) }
  it { expect(field.(:background).accept).to eq("image/jpeg,image/png,image/webp") }
  it { expect(field.(:background).help).to eq(I18n.t("avo.broadcast_scene.background_hint")) }
  it { expect(field.(:obs_url).name).to eq(I18n.t("avo.broadcast_scene.obs_url")) }
  it { expect(field.(:obs_url).as_html).to be(true) }
end
