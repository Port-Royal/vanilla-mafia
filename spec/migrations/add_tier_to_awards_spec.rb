# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261219120000_add_tier_to_awards"

RSpec.describe AddTierToAwards do
  let(:migration) { described_class.new }
  let(:connection) { ActiveRecord::Base.connection }
  let(:tier_column) { connection.columns(:awards).find { |column| column.name == "tier" } }

  # Each run reverses the migration first, so awards saved before it existed get their tier from the migration.
  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { migration.migrate(direction) }
    Award.reset_column_information
  end

  after { Award.reset_column_information }

  describe "#up" do
    before do
      migrate(:down)
      connection.execute("INSERT INTO awards (title, created_at, updated_at) VALUES ('Старая', '2025-01-01', '2025-01-01')")
      migrate(:up)
    end

    it "makes the awards saved before it regular, leaving their tiers to the admin" do
      expect(Award.find_by!(title: "Старая")).to be_regular
    end

    it "refuses an award without a tier" do
      expect(tier_column.null).to be(false)
    end

    it "stores the tier as a number" do
      expect(tier_column.type).to eq(:integer)
    end
  end

  describe "#down" do
    before { migrate(:down) }

    it "drops the column" do
      expect(tier_column).to be_nil
    end
  end
end
