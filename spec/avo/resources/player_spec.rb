# frozen_string_literal: true

require "rails_helper"

RSpec.describe Avo::Resources::Player do
  subject(:resource) { described_class.new(record: player, view: :index) }

  let_it_be(:player) { create(:player) }

  before { resource.detect_fields }

  describe "fields" do
    let(:fields) { resource.items.index_by(&:id) }

    it "does not include position" do
      expect(resource.items.map(&:id)).not_to include(:position)
    end

    it "declares each field with its type" do
      expect(fields.transform_values(&:class)).to eq(
        id: Avo::Fields::IdField,
        name: Avo::Fields::TextField,
        comment: Avo::Fields::TextareaField,
        photo: Avo::Fields::FileField,
        user: Avo::Fields::HasOneField,
        game_participations: Avo::Fields::HasManyField,
        player_awards: Avo::Fields::HasManyField
      )
    end

    it "makes name required and sortable" do
      expect(fields[:name]).to have_attributes(required: true, sortable: true)
    end
  end

  describe "search query" do
    let_it_be(:cyrillic_player) { create(:player, name: "Иван") }
    let_it_be(:ascii_player) { create(:player, name: "Alexei") }

    def run_search(q)
      Avo::ExecutionContext.new(
        target: described_class.search[:query],
        query: Player.all,
        params: { q: q }
      ).handle
    end

    it "executes without raising a SQLite syntax error" do
      expect { run_search("anything").to_a }.not_to raise_error
    end

    it "matches ASCII names case-insensitively" do
      expect(run_search("ALEX")).to contain_exactly(ascii_player)
    end

    it "matches Cyrillic names by exact-case substring" do
      expect(run_search("Иван")).to contain_exactly(cyrillic_player)
    end
  end
end
