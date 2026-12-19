require "rails_helper"

RSpec.describe HallOfFameService do
  describe ".call" do
    let_it_be(:player1) { create(:player, name: "Алексей") }
    let_it_be(:player2) { create(:player, name: "Борис") }
    let_it_be(:organizer1) { create(:player, name: "Ведущий") }
    let_it_be(:organizer2) { create(:player, name: "Главный") }
    let_it_be(:season4) { create(:competition, :season, name: "Сезон 4", started_on: Date.new(2024, 1, 1)) }
    let_it_be(:season5) { create(:competition, :season, name: "Сезон 5", started_on: Date.new(2025, 1, 1)) }
    let_it_be(:player_award_type) { create(:award, title: "Лучший игрок", staff: false) }
    let_it_be(:player_award_type2) { create(:award, title: "Лучший стратег", staff: false) }
    let_it_be(:staff_award_type) { create(:award, title: "Лучший ведущий", staff: true) }
    let_it_be(:staff_award_type2) { create(:award, title: "Лучший организатор", staff: true) }
    let_it_be(:player_award2) { create(:player_award, player: player1, award: player_award_type2, competition: season5, position: 2) }
    let_it_be(:player_award1) { create(:player_award, player: player1, award: player_award_type, competition: season4, position: 1) }
    let_it_be(:player_award3) { create(:player_award, player: player2, award: player_award_type, competition: season4, position: 3) }
    let_it_be(:staff_award2) { create(:player_award, player: organizer1, award: staff_award_type2, competition: season5, position: 2) }
    let_it_be(:staff_award1) { create(:player_award, player: organizer1, award: staff_award_type, competition: season4, position: 1) }
    let_it_be(:staff_award3) { create(:player_award, player: organizer2, award: staff_award_type, competition: season4, position: 3) }
    let(:result) { described_class.call }
    let(:player_awards) { result.player_entries.to_h { |entry| [ entry.player, entry.player_awards ] } }
    let(:staff_awards) { result.staff_entries.to_h { |entry| [ entry.player, entry.player_awards ] } }

    it "returns a Result" do
      expect(result).to be_a(described_class::Result)
    end

    it "returns only the cards' entries" do
      expect(described_class::Result.members).to eq(%i[player_entries staff_entries])
    end

    it "returns player awards grouped by player" do
      expect(player_awards.keys).to contain_exactly(player1, player2)
      expect(player_awards.fetch(player1)).to eq([ player_award2, player_award1 ])
      expect(player_awards.fetch(player2)).to eq([ player_award3 ])
    end

    it "returns staff awards grouped by player" do
      expect(staff_awards.keys).to contain_exactly(organizer1, organizer2)
      expect(staff_awards.fetch(organizer1)).to eq([ staff_award2, staff_award1 ])
      expect(staff_awards.fetch(organizer2)).to eq([ staff_award3 ])
    end

    it "does not include staff awards in player awards" do
      expect(player_awards.keys).not_to include(organizer1, organizer2)
    end

    it "does not include player awards in staff awards" do
      expect(staff_awards.keys).not_to include(player1, player2)
    end

    it "eager loads player association on player awards" do
      expect(player_awards.fetch(player1).first.association(:player)).to be_loaded
    end

    it "eager loads award association on player awards" do
      expect(player_awards.fetch(player1).first.association(:award)).to be_loaded
    end

    it "eager loads player association on staff awards" do
      expect(staff_awards.fetch(organizer1).first.association(:player)).to be_loaded
    end

    it "eager loads award association on staff awards" do
      expect(staff_awards.fetch(organizer1).first.association(:award)).to be_loaded
    end

    it "eager loads competition association on player awards" do
      expect(player_awards.fetch(player1).first.association(:competition)).to be_loaded
    end

    it "eager loads competition association on staff awards" do
      expect(staff_awards.fetch(organizer1).first.association(:competition)).to be_loaded
    end

    it "eager loads photo attachment on players" do
      player_award = player_awards.fetch(player1).first
      expect(player_award.player.association(:photo_attachment)).to be_loaded
    end

    it "eager loads icon attachment on awards" do
      player_award = player_awards.fetch(player1).first
      expect(player_award.award.association(:icon_attachment)).to be_loaded
    end

    it "returns player awards ordered by competition started_on descending" do
      expect(player_awards.fetch(player1)).to eq([ player_award2, player_award1 ])
    end

    it "returns staff awards ordered by competition started_on descending" do
      expect(staff_awards.fetch(organizer1)).to eq([ staff_award2, staff_award1 ])
    end

    context "when no awards exist" do
      let(:empty_result) { described_class.call }

      before do
        PlayerAward.destroy_all
      end

      it "returns empty player_awards" do
        expect(empty_result.player_entries).to be_empty
      end

      it "returns empty staff_awards" do
        expect(empty_result.staff_entries).to be_empty
      end
    end
  end
  describe "entries for the hall of fame page" do
    let_it_be(:old_season) { create(:competition, :season, name: "Сезон 1", started_on: Date.new(2021, 1, 1)) }
    let_it_be(:new_season) { create(:competition, :season, name: "Сезон 2", started_on: Date.new(2022, 1, 1)) }
    # Created before first_award, so id order and position order disagree; 10 sorts before 2 as text.
    let_it_be(:second_award) { create(:award, title: "Глаз-алмаз", position: 10) }
    let_it_be(:first_award) do
      create(:award, title: "Победитель", position: 2).tap do |award|
        award.icon.attach(io: StringIO.new("icon"), filename: "icon.png", content_type: "image/png")
      end
    end
    let_it_be(:unplaced_award) { create(:award, title: "Без места") }
    let_it_be(:later_unplaced_award) { create(:award, title: "Тоже без места") }
    let_it_be(:staff_award) { create(:award, title: "Организатор", staff: true) }
    let_it_be(:champion) do
      create(:player, name: "Чемпион").tap do |player|
        player.photo.attach(io: Rails.root.join("spec/fixtures/files/selfie.jpg").open, filename: "selfie.jpg",
                            content_type: "image/jpeg")
      end
    end
    let_it_be(:recent) { create(:player, name: "Свежий") }
    let_it_be(:earlier) { create(:player, name: "Давний") }
    let_it_be(:same_season) { create(:player, name: "Ровесник") }
    let_it_be(:organizer) { create(:player, name: "Ведущий") }

    before_all do
      create(:player_award, player: earlier, award: first_award, competition: old_season)
      create(:player_award, player: earlier, award: second_award, competition: old_season)
      create(:player_award, player: champion, award: later_unplaced_award, competition: new_season)
      create(:player_award, player: champion, award: second_award, competition: new_season)
      create(:player_award, player: champion, award: unplaced_award, competition: old_season)
      create(:player_award, player: champion, award: second_award, competition: old_season)
      create(:player_award, player: champion, award: first_award)
      create(:player_award, player: same_season, award: second_award, competition: new_season)
      create(:player_award, player: recent, award: first_award, competition: new_season)
      create(:player_award, player: organizer, award: staff_award)
    end

    let(:result) { described_class.call }
    let(:entries) { result.player_entries }
    let(:champion_entry) { entries.find { |entry| entry.player == champion } }

    it "puts the holders of the latest season's highest award first, more awards breaking a tie" do
      expect(entries.map(&:player)).to eq([ recent, champion, same_season, earlier ])
    end

    it "counts every award record of a player" do
      expect(champion_entry.awards_count).to eq(5)
    end

    it "merges repeat wins into one badge per award, by award position, unplaced awards last by id" do
      expect(champion_entry.badges.map(&:award)).to eq([ first_award, second_award, unplaced_award, later_unplaced_award ])
    end

    it "lists the competitions of a badge newest first" do
      expect(champion_entry.badges.second.competitions).to eq([ new_season, old_season ])
    end

    it "lists no competitions for an award won without one" do
      expect(champion_entry.badges.first.competitions).to eq([])
    end

    it "builds badges for the other players too" do
      expect(entries.last.badges.map(&:award)).to eq([ first_award, second_award ])
    end

    it "eager loads player photo blobs" do
      expect(champion_entry.player.photo_attachment.association(:blob)).to be_loaded
    end

    it "eager loads award icon blobs" do
      expect(champion_entry.badges.first.award.icon_attachment.association(:blob)).to be_loaded
    end

    it "returns staff entries separately" do
      expect(result.staff_entries.map(&:player)).to eq([ organizer ])
    end

    it "builds staff badges" do
      expect(result.staff_entries.first.badges.map(&:award)).to eq([ staff_award ])
    end
  end

  describe "ranking" do
    include SqlQueries

    let_it_be(:old_season) { create(:competition, :season, name: "Сезон 2023", started_on: Date.new(2023, 1, 1)) }
    # Started after new_season, so only its season can put it behind new_season's records.
    let_it_be(:old_series) do
      create(:competition, :series, name: "Поздняя серия", parent: old_season, started_on: Date.new(2024, 3, 1))
    end
    let_it_be(:new_season) { create(:competition, :season, name: "Сезон 2024", started_on: Date.new(2024, 1, 1)) }
    let_it_be(:new_series) do
      create(:competition, :series, name: "Серия 2024", parent: new_season, started_on: Date.new(2024, 6, 1))
    end
    let_it_be(:new_round) { create(:competition, :round, name: "Тур 2024", parent: new_series) }
    let_it_be(:undated_season) { create(:competition, :season, name: "Сезон без даты") }
    let_it_be(:gold_high) { create(:award, title: "Чемпион", tier: :gold, position: 1) }
    let_it_be(:gold_low) { create(:award, title: "Финалист", tier: :gold, position: 2) }
    let_it_be(:silver) { create(:award, title: "Серебро", tier: :silver, position: 1) }
    let_it_be(:regular_top) { create(:award, title: "Лучший шериф", position: 1) }
    let_it_be(:regular_next) { create(:award, title: "Лучший дон", position: 5) }
    let_it_be(:regular_unplaced) { create(:award, title: "Без места") }
    let_it_be(:staff_gold) { create(:award, title: "Главный ведущий", staff: true, tier: :gold) }
    let_it_be(:staff_regular) { create(:award, title: "Ведущий сезона", staff: true) }

    let(:result) { described_class.call }
    let(:ranked) { result.player_entries.map(&:player) }

    def award!(player, award, competition = nil)
      create(:player_award, player:, award:, competition:)
    end

    context "when players hold awards of different tiers" do
      let_it_be(:gold_holder) { create(:player, name: "Золотой") }
      let_it_be(:silver_holder) { create(:player, name: "Серебряный") }
      let_it_be(:regular_holder) { create(:player, name: "Простой") }

      before_all do
        award!(gold_holder, gold_low, old_season)
        award!(silver_holder, silver, new_season)
        award!(regular_holder, regular_top, new_season)
        award!(regular_holder, regular_next, new_season)
        award!(regular_holder, regular_unplaced, new_season)
      end

      it "puts gold before silver before regular, whatever the season or the count" do
        expect(ranked).to eq([ gold_holder, silver_holder, regular_holder ])
      end
    end

    context "when a player's best award is of a lower tier than another record's season" do
      let_it_be(:old_gold) { create(:player, name: "Старое золото") }
      let_it_be(:new_silver) { create(:player, name: "Новое серебро") }

      before_all do
        award!(old_gold, gold_low, old_season)
        award!(new_silver, silver, new_season)
        award!(new_silver, regular_top, new_season)
      end

      it "ranks by the gold record" do
        expect(ranked).to eq([ old_gold, new_silver ])
      end
    end

    context "when gold holders won in different seasons" do
      let_it_be(:veteran) { create(:player, name: "Ветеран") }
      let_it_be(:newcomer) { create(:player, name: "Новичок") }

      before_all do
        award!(veteran, gold_high, old_season)
        award!(newcomer, gold_low, new_season)
      end

      it "puts the winner of the latest season first, even with a lower award" do
        expect(ranked).to eq([ newcomer, veteran ])
      end
    end

    context "when an older season was added later" do
      let_it_be(:archive_season) { create(:competition, :season, name: "Архивный сезон", started_on: Date.new(2010, 1, 1)) }
      let_it_be(:archive_winner) { create(:player, name: "Архивный чемпион") }
      let_it_be(:newcomer) { create(:player, name: "Новичок") }

      before_all do
        award!(archive_winner, gold_high, archive_season)
        award!(newcomer, gold_low, new_season)
      end

      it "goes by the start date, not by when the season was added" do
        expect(ranked).to eq([ newcomer, archive_winner ])
      end
    end

    context "when a record sits on a series" do
      let_it_be(:old_series_winner) { create(:player, name: "Победитель поздней серии") }
      let_it_be(:new_season_winner) { create(:player, name: "Победитель сезона") }

      before_all do
        award!(old_series_winner, gold_high, old_series)
        award!(new_season_winner, gold_low, new_season)
      end

      it "counts it as its season, not by the series' own start" do
        expect(ranked).to eq([ new_season_winner, old_series_winner ])
      end
    end

    context "when records of one season sit on different levels of it" do
      let_it_be(:round_winner) { create(:player, name: "Победитель тура") }
      let_it_be(:season_winner) { create(:player, name: "Победитель сезона") }

      before_all do
        award!(round_winner, gold_low, new_round)
        award!(season_winner, gold_high, new_season)
      end

      it "treats them as one season, so the higher award wins" do
        expect(ranked).to eq([ season_winner, round_winner ])
      end
    end

    context "when holders of one tier won in the same season" do
      let_it_be(:finalist) { create(:player, name: "Финалист") }
      let_it_be(:champion) { create(:player, name: "Чемпион") }

      before_all do
        award!(finalist, gold_low, new_season)
        award!(champion, gold_high, new_season)
      end

      it "puts the holder of the award higher in the hierarchy first" do
        expect(ranked).to eq([ champion, finalist ])
      end
    end

    context "when an award has no position" do
      let_it_be(:unplaced) { create(:player, name: "Без позиции") }
      let_it_be(:placed) { create(:player, name: "С позицией") }

      before_all do
        award!(unplaced, regular_unplaced, new_season)
        award!(placed, regular_next, new_season)
      end

      it "ranks it below the placed awards" do
        expect(ranked).to eq([ placed, unplaced ])
      end
    end

    context "when records have no season" do
      let_it_be(:without_competition) { create(:player, name: "Без турнира") }
      let_it_be(:undated) { create(:player, name: "Без даты") }
      let_it_be(:dated) { create(:player, name: "С датой") }

      before_all do
        award!(without_competition, gold_high)
        award!(undated, gold_low, undated_season)
        award!(dated, gold_high, new_season)
      end

      # A season without a start date is taken for one still being set up, the newest, as on the player profile.
      it "puts a season without a start date first, then the dated ones, then records without a competition" do
        expect(ranked).to eq([ undated, dated, without_competition ])
      end
    end

    context "when two seasons started on the same day" do
      let_it_be(:earlier_twin) { create(:competition, :season, name: "Сезон-близнец 1", started_on: Date.new(2025, 1, 1)) }
      let_it_be(:later_twin) { create(:competition, :season, name: "Сезон-близнец 2", started_on: Date.new(2025, 1, 1)) }
      let_it_be(:earlier_twin_winner) { create(:player, name: "Первый близнец") }
      let_it_be(:later_twin_winner) { create(:player, name: "Второй близнец") }

      before_all do
        award!(earlier_twin_winner, gold_high, earlier_twin)
        award!(later_twin_winner, gold_low, later_twin)
      end

      it "keeps them apart, the one created later first, before the award's place" do
        expect(ranked).to eq([ later_twin_winner, earlier_twin_winner ])
      end
    end

    context "when seasons sit under a common root" do
      let_it_be(:league) { create(:competition, :tournament, name: "Лига", started_on: Date.new(2020, 1, 1)) }
      let_it_be(:league_old) { create(:competition, :season, name: "Лига 2021", parent: league, started_on: Date.new(2021, 1, 1)) }
      let_it_be(:league_new) { create(:competition, :season, name: "Лига 2025", parent: league, started_on: Date.new(2025, 1, 1)) }
      let_it_be(:league_new_stage) { create(:competition, :series, name: "Этап 2025", parent: league_new) }
      let_it_be(:old_league_winner) { create(:player, name: "Старый победитель лиги") }
      let_it_be(:new_stage_winner) { create(:player, name: "Победитель этапа") }

      before_all do
        award!(old_league_winner, gold_high, league_old)
        award!(new_stage_winner, gold_low, league_new_stage)
      end

      it "takes each record's season from the nearest season above it, not from the root" do
        expect(ranked).to eq([ new_stage_winner, old_league_winner ])
      end
    end

    context "when a record sits on a standalone tournament" do
      let_it_be(:cup) { create(:competition, :tournament, name: "Кубок", started_on: Date.new(2025, 6, 1)) }
      let_it_be(:cup_final) { create(:competition, :round, name: "Финал кубка", parent: cup, started_on: Date.new(2019, 1, 1)) }
      let_it_be(:cup_winner) { create(:player, name: "Обладатель кубка") }
      let_it_be(:season_winner) { create(:player, name: "Победитель сезона") }

      before_all do
        award!(cup_winner, gold_low, cup_final)
        award!(season_winner, gold_high, new_season)
      end

      it "ranks it by the tournament, its root" do
        expect(ranked).to eq([ cup_winner, season_winner ])
      end
    end

    context "when players tie on their best records" do
      let_it_be(:second_silver) { create(:player, name: "Второе серебро") }
      let_it_be(:second_regular) { create(:player, name: "Второе простое") }

      before_all do
        award!(second_regular, gold_high, new_season)
        award!(second_regular, regular_top, new_season)
        award!(second_silver, gold_high, new_season)
        award!(second_silver, silver, old_season)
      end

      it "compares their next-best records" do
        expect(ranked).to eq([ second_silver, second_regular ])
      end
    end

    context "when one player's records are another's plus more" do
      let_it_be(:fewer) { create(:player, name: "Аркадий") }
      let_it_be(:more) { create(:player, name: "Яков") }

      before_all do
        award!(fewer, gold_high, new_season)
        award!(more, gold_high, new_season)
        award!(more, regular_unplaced)
      end

      it "puts the player with more awards first" do
        expect(ranked).to eq([ more, fewer ])
      end
    end

    context "when players' records rank the same" do
      let_it_be(:boris) { create(:player, name: "Борис") }
      let_it_be(:anna) { create(:player, name: "Анна") }

      before_all do
        # Boris's series started later, so his record loads first; only the name can put Anna first.
        award!(boris, silver, new_series)
        award!(anna, silver, new_season)
      end

      # Names are unique (players.name has a unique index), so the name settles every tie left.
      it "orders them by name" do
        expect(ranked).to eq([ anna, boris ])
      end
    end

    context "when a player holds awards of every tier" do
      let_it_be(:collector) { create(:player, name: "Коллекционер") }

      before_all do
        award!(collector, regular_top, new_season)
        award!(collector, silver, old_season)
        award!(collector, gold_low, old_season)
        award!(collector, gold_high)
      end

      it "orders the badges by tier, then by position" do
        expect(result.player_entries.first.badges.map(&:award)).to eq([ gold_high, gold_low, silver, regular_top ])
      end

      it "keeps the card's records newest competition first" do
        expect(result.player_entries.first.player_awards.map(&:award)).to eq([ regular_top, silver, gold_low, gold_high ])
      end
    end

    context "when organizers hold awards of different tiers" do
      let_it_be(:busy_organizer) { create(:player, name: "Занятой") }
      let_it_be(:gold_organizer) { create(:player, name: "Золотой ведущий") }

      before_all do
        award!(busy_organizer, staff_regular, new_season)
        award!(busy_organizer, staff_regular, new_series)
        award!(gold_organizer, staff_gold, old_season)
      end

      it "ranks the organizers by the same rule" do
        expect(result.staff_entries.map(&:player)).to eq([ gold_organizer, busy_organizer ])
      end
    end

    context "when records sit deep in several seasons" do
      let_it_be(:round_player) { create(:player, name: "Игрок тура") }
      let_it_be(:series_player) { create(:player, name: "Игрок серии") }
      let_it_be(:another_season) { create(:competition, :season, started_on: Date.new(2022, 1, 1)) }
      let_it_be(:another_series) { create(:competition, :series, parent: another_season) }
      let_it_be(:another_round) { create(:competition, :round, parent: another_series) }
      let_it_be(:late_player) { create(:player, name: "Поздний игрок") }

      before_all do
        award!(round_player, silver, new_round)
        award!(series_player, silver, old_series)
      end

      it "finds the seasons without a query per record" do
        expect { award!(late_player, silver, another_round) }.not_to(change { queries_during { described_class.call }.size })
      end
    end
  end
end
