# frozen_string_literal: true

require "rails_helper"
require_relative "../../db/migrate/20261219120100_set_existing_award_tiers"

RSpec.describe SetExistingAwardTiers do
  let(:migration) { described_class.new }

  let_it_be(:winner) { create(:award, title: "Победитель") }
  let_it_be(:best_player) { create(:award, title: "Лучший игрок") }
  let_it_be(:favourite) { create(:award, title: "Любимый игрок") }
  let_it_be(:citizen) { create(:award, title: "Самый примерный горожанин") }
  let_it_be(:mafioso) { create(:award, title: "Самый коварный мафиози") }
  let_it_be(:sheriff) { create(:award, title: "Самый отважный шериф") }
  let_it_be(:godfather) { create(:award, title: "Крёстный отец") }
  let_it_be(:eagle_eye) { create(:award, title: "Глаз-алмаз") }
  let_it_be(:lookalike) { create(:award, title: "победитель") }
  let_it_be(:staff_award) { create(:award, title: "Лучший ведущий", staff: true) }
  let_it_be(:demoted, refind: true) { create(:award, title: "Почётный трупак", tier: :silver) }

  def migrate(*directions)
    ActiveRecord::Migration.suppress_messages { directions.each { |direction| migration.migrate(direction) } }
  end

  describe "#up" do
    before { migrate(:up) }

    it "makes the awards shown with gold icons gold" do
      expect([ winner, best_player, favourite ].map { |award| award.reload.tier }).to all(eq("gold"))
    end

    it "makes the role awards silver" do
      expect([ citizen, mafioso, sheriff, godfather ].map { |award| award.reload.tier }).to all(eq("silver"))
    end

    it "leaves the other awards regular, staff awards included" do
      expect([ eagle_eye, staff_award ].map { |award| award.reload.tier }).to all(eq("regular"))
    end

    it "matches titles exactly" do
      expect(lookalike.reload).to be_regular
    end

    it "leaves titles it does not name as they are" do
      expect(demoted.reload).to be_silver
    end
  end

  describe "#down" do
    before { migrate(:up, :down) }

    it "makes the awards it tiered regular again" do
      expect([ winner, best_player, favourite, citizen, mafioso, sheriff, godfather ].map { |award| award.reload.tier })
        .to all(eq("regular"))
    end

    it "leaves titles it does not name as they are" do
      expect(demoted.reload).to be_silver
    end
  end
end
