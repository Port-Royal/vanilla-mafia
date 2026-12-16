# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Resources::CompetitionVideo do
  subject(:resource) { described_class.new(record: video, view: :index) }

  let_it_be(:video) { create(:competition_video) }

  before { resource.detect_fields }

  let(:items) { resource.items }
  let(:field) { ->(id) { items.find { |f| f.id == id } } }

  it { expect(described_class.visible_on_sidebar).to be(false) }
  it { expect(field.(:id)).to be_a(Avo::Fields::IdField) }
  it { expect(field.(:position).help).to eq(I18n.t("avo.competition_video.position_hint")) }
  it { expect(field.(:competition)).to be_a(Avo::Fields::BelongsToField) }
  it { expect(field.(:title)).to be_a(Avo::Fields::TextField) }
  it { expect(field.(:url)).to be_a(Avo::Fields::TextField) }
  it { expect(field.(:url).as_html).to be(true) }
  it { expect(field.(:url).required).to be(true) }
  it { expect(field.(:position)).to be_a(Avo::Fields::NumberField) }
  it { expect(field.(:position).sortable).to be_truthy }
end
