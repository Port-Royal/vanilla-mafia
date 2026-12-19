# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261219130000_remove_win_from_game_participations"

RSpec.describe RemoveWinFromGameParticipations do
  let(:migration) { described_class.new }
  let(:connection) { ActiveRecord::Base.connection }
  let(:win_column) { connection.columns(:game_participations).find { |column| column.name == "win" } }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { migration.migrate(direction) }
    GameParticipation.reset_column_information
  end

  after { GameParticipation.reset_column_information }

  describe "#up" do
    before do
      migrate(:down)
      migrate(:up)
    end

    it "drops the column" do
      expect(win_column).to be_nil
    end
  end

  # The rollback brings the column back as it was, a boolean defaulting to false; its old values are gone for good.
  describe "#down" do
    before { migrate(:down) }

    it "restores a boolean column" do
      expect(win_column.type).to eq(:boolean)
    end

    it "defaults it to false" do
      expect(win_column.default).to be(false)
    end

    it "lets it be null" do
      expect(win_column.null).to be(true)
    end
  end
end
