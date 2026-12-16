# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Resources::BroadcastStyle do
  subject(:resource) { described_class.new(record: style, view: :show) }

  let_it_be(:style) { create(:broadcast_style, fixtures: %w[classic/soon.html]) }

  before { resource.detect_fields }

  let(:items) { resource.items }
  let(:field) { ->(id) { items.find { |f| f.id == id } } }

  it { expect(described_class.visible_on_sidebar).to be(true) }
  it { expect(field.(:name)).to be_a(Avo::Fields::TextField) }
  it { expect(field.(:id)).to be_a(Avo::Fields::IdField) }
  it { expect(field.(:name).required).to be(true) }
  it { expect([ field.(:name).sortable, field.(:position).sortable ]).to eq([ true, true ]) }
  it { expect(field.(:slug)).to be_a(Avo::Fields::TextField) }
  it { expect(field.(:scenes)).to be_a(Avo::Fields::TextField) }
  it { expect(field.(:slug).help).to eq(I18n.t("avo.broadcast_style.slug_hint")) }
  it { expect(field.(:position)).to be_a(Avo::Fields::NumberField) }
  it { expect(field.(:fallback)).to be_a(Avo::Fields::BooleanField) }
  it { expect(field.(:fallback).help).to eq(I18n.t("avo.broadcast_style.fallback_hint")) }
  it { expect(field.(:files)).to be_a(Avo::Fields::FilesField) }
  it { expect(field.(:files).help).to eq(I18n.t("avo.broadcast_style.files_hint")) }
  it { expect(field.(:files).accept).to eq(BroadcastStyle::CONTENT_TYPES.keys.map { |extension| ".#{extension}" }.join(",")) }
  it { expect(field.(:files).view_type).to eq(:list) }
  it { expect(field.(:scenes).as_html).to be(true) }
end
