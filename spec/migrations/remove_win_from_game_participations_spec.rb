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

  # SQLite cannot drop a column in place: Rails copies the table without it, so the rows, the indexes and the foreign
  # keys have to come through the copy.
  describe "#up" do
    let_it_be(:game) { create(:game) }
    let_it_be(:player) { create(:player) }
    let_it_be(:role) { create(:role) }
    let(:participation) { GameParticipation.find_by!(game: game, player: player) }
    let(:foreign_key_targets) { connection.foreign_keys(:game_participations).map(&:to_table) }

    before do
      migrate(:down)
      connection.execute(<<~SQL.squish)
        INSERT INTO game_participations (game_id, player_id, role_code, seat, plus, win, created_at, updated_at)
        VALUES (#{game.id}, #{player.id}, '#{role.code}', 3, 1.5, 1, '2025-01-01', '2025-01-01')
      SQL
      migrate(:up)
    end

    it "drops the column" do
      expect(win_column).to be_nil
    end

    it "keeps the participation's score" do
      expect(participation.plus).to eq(BigDecimal("1.5"))
    end

    it "keeps the participation's role" do
      expect(participation.role_code).to eq(role.code)
    end

    it "keeps one seat per player in a game" do
      expect(connection.index_exists?(:game_participations, %i[game_id seat], unique: true)).to be(true)
    end

    it "keeps the foreign keys to games, players and roles" do
      expect(foreign_key_targets).to contain_exactly("games", "players", "roles")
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
