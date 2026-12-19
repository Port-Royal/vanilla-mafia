# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Resources::Award do
  describe "fields" do
    subject(:resource) { described_class.new(record: award, view: :index) }

    let_it_be(:award) { create(:award) }
    let(:fields) { resource.items.index_by(&:id) }

    before { resource.detect_fields }

    it "declares the icon as a file field" do
      expect(fields[:icon]).to be_a(Avo::Fields::FileField)
    end

    it "declares the tier as a select" do
      expect(fields[:tier]).to be_a(Avo::Fields::SelectField)
    end

    it "offers the tiers gold first, by their translated names" do
      expect(fields[:tier].options_for_select).to eq("Золотая" => "gold", "Серебряная" => "silver", "Простая" => "regular")
    end
  end

  describe "index_query" do
    let_it_be(:staff_award) { create(:award, title: "Staff Award", staff: true, tier: :silver, position: 1) }
    let_it_be(:player_award_b) { create(:award, title: "Player Award B", staff: false, position: 2) }
    let_it_be(:player_award_a) { create(:award, title: "Player Award A", staff: false, position: 1) }

    it "sorts non-staff awards before staff awards, then by position" do
      result = Avo::ExecutionContext.new(
        target: described_class.index_query,
        query: Award.all
      ).handle

      expect(result.pluck(:id)).to eq([ player_award_a.id, player_award_b.id, staff_award.id ])
    end
  end
end
