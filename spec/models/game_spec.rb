require 'rails_helper'

RSpec.describe Game, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:competition) }
    it { is_expected.to have_many(:game_participations).dependent(:destroy) }
    it { is_expected.to have_many(:game_protocol_tombstones).dependent(:delete_all) }
    it { is_expected.to have_one(:game_writer).dependent(:delete) }
    it { is_expected.to have_one(:game_host_state).dependent(:delete) }
    it { is_expected.to have_many(:players).through(:game_participations) }
    it { is_expected.to have_many(:game_breakdowns).dependent(:nullify) }
  end

  describe 'validations' do
    subject { create(:game) }

    it { is_expected.to validate_presence_of(:game_number) }
    it { is_expected.to validate_numericality_of(:game_number).only_integer }
    it { is_expected.to validate_uniqueness_of(:game_number).scoped_to(:competition_id, :played_on, :table_number).with_message(:taken_on_day) }
    it { is_expected.to define_enum_for(:result).with_values(described_class::RESULTS).backed_by_column_of_type(:string) }
    it { is_expected.to validate_numericality_of(:table_number).only_integer.is_greater_than(0).allow_nil }

    it "allows nil table_number" do
      game = build(:game, table_number: nil)
      expect(game).to be_valid
    end

    it "accepts positive integer table_number" do
      game = build(:game, table_number: 3)
      expect(game).to be_valid
    end

    it "rejects zero table_number" do
      game = build(:game, table_number: 0)
      expect(game).not_to be_valid
      expect(game.errors[:table_number]).to be_present
    end

    it "rejects negative table_number" do
      game = build(:game, table_number: -1)
      expect(game).not_to be_valid
      expect(game.errors[:table_number]).to be_present
    end

    it { is_expected.to validate_numericality_of(:games_total).only_integer.is_greater_than(0).allow_nil }

    context "with games_total" do
      subject(:game) { build(:game, game_number: 3, games_total: games_total) }

      context "when games_total is blank" do
        let(:games_total) { nil }

        it { is_expected.to be_valid }
      end

      context "when games_total equals game_number" do
        let(:games_total) { 3 }

        it { is_expected.to be_valid }
      end

      context "when games_total is greater than game_number" do
        let(:games_total) { 8 }

        it { is_expected.to be_valid }
      end

      context "when games_total is less than game_number" do
        let(:games_total) { 2 }

        it "is invalid with an error on games_total" do
          game.validate
          expect(game.errors.added?(:games_total, :greater_than_or_equal_to, count: 3)).to be(true)
        end
      end
    end

    context "with game_number already taken in the competition" do
      subject(:game) { build(:game, competition: existing.competition, game_number: existing.game_number, played_on:, table_number:) }

      let_it_be(:existing) { create(:game, game_number: 1, played_on: Date.new(2026, 11, 1), table_number: 1) }
      let(:table_number) { 1 }

      context "when played on another day" do
        let(:played_on) { Date.new(2026, 11, 2) }

        it { is_expected.to be_valid }

        it "saves to the database" do
          expect { game.save! }.to change(Game, :count).by(1)
        end
      end

      context "when played on the same day" do
        let(:played_on) { existing.played_on }

        it "is invalid with a taken error on game_number" do
          game.validate
          expect(game.errors.of_kind?(:game_number, :taken)).to be(true)
        end

        it "explains the error in full" do
          game.validate
          expect(game.errors.full_messages_for(:game_number)).to eq([ "Номер игры уже есть в этом соревновании за этим столом в этот день" ])
        end

        context "when validation is skipped" do
          subject(:game) { build(:game, competition: existing.competition, game_number: 1, played_on:, table_number:, slug: "same-day-duplicate") }

          it "is refused by the database" do
            expect { game.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
          end
        end

        context "when played at another table" do
          let(:table_number) { 2 }

          it { is_expected.to be_valid }

          it "saves to the database" do
            expect { game.save! }.to change(Game, :count).by(1)
          end
        end

        context "when the table is blank" do
          let(:table_number) { nil }

          it { is_expected.to be_valid }
        end
      end

      context "when played on is blank" do
        let(:played_on) { nil }

        it { is_expected.to be_valid }
      end

      context "when played on is blank for both games" do
        let_it_be(:undated) { create(:game, competition: existing.competition, game_number: 2, played_on: nil, table_number: 1) }

        subject(:game) { build(:game, competition: undated.competition, game_number: 2, played_on: nil, table_number: 1) }

        it "is invalid with a taken error on game_number" do
          game.validate
          expect(game.errors.of_kind?(:game_number, :taken)).to be(true)
        end

        context "when validation is skipped" do
          subject(:game) { build(:game, competition: undated.competition, game_number: 2, played_on: nil, table_number: 1, slug: "undated-duplicate") }

          it "is refused by the database" do
            expect { game.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
          end
        end
      end
    end

    context "with the same game_number on the same day and both tables blank" do
      subject(:game) { build(:game, competition: existing.competition, game_number: 3, played_on: existing.played_on) }

      let_it_be(:existing) { create(:game, game_number: 3, played_on: Date.new(2026, 11, 1), table_number: nil) }

      it "is invalid with a taken error on game_number" do
        game.validate
        expect(game.errors.of_kind?(:game_number, :taken)).to be(true)
      end

      context "when validation is skipped" do
        subject(:game) { build(:game, competition: existing.competition, game_number: 3, played_on: existing.played_on, slug: "tableless-duplicate") }

        it "is refused by the database" do
          expect { game.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
        end
      end
    end

    context "with the same game_number on the same day in another competition" do
      subject(:game) { build(:game, game_number: existing.game_number, played_on: existing.played_on) }

      let_it_be(:existing) { create(:game, game_number: 1, played_on: Date.new(2026, 11, 1)) }

      it { is_expected.to be_valid }
    end

    context "when game_number is blank and games_total is set" do
      subject(:game) { build(:game, game_number: nil, games_total: 8) }

      it "reports only the missing game_number" do
        game.validate
        expect(game.errors.attribute_names).to eq([ :game_number ])
      end
    end

    it 'rejects invalid result values' do
      game = build(:game)
      game.result = "invalid"
      expect(game).not_to be_valid
      expect(game.errors[:result]).to be_present
    end

    it 'allows same game_number across different competitions' do
      comp_a = create(:competition, :series)
      comp_b = create(:competition, :series)
      create(:game, game_number: 1, competition: comp_a)
      game = build(:game, game_number: 1, competition: comp_b)
      expect(game).to be_valid
    end

    it 'rejects duplicate game_number within same competition' do
      comp = create(:competition, :series)
      create(:game, game_number: 1, competition: comp)
      game = build(:game, game_number: 1, competition: comp)
      expect(game).not_to be_valid
      expect(game.errors[:game_number]).to be_present
    end
  end

  describe 'draw result' do
    let(:game) { build(:game, result: "draw") }

    it 'is valid' do
      expect(game).to be_valid
    end

    it 'exposes the draw value' do
      expect(described_class::RESULTS[:draw]).to eq("draw")
    end
  end

  describe '#roles_public?' do
    {
      [ "in_progress", true ] => false,
      [ "in_progress", false ] => true,
      [ "draw", true ] => true,
      [ "peace_victory", false ] => true
    }.each do |(result, hide_roles), expected|
      context "when result is #{result} and hide_roles is #{hide_roles}" do
        let(:game) { build(:game, result:, hide_roles:) }

        it "returns #{expected}" do
          expect(game.roles_public?).to be(expected)
        end
      end
    end
  end

  describe '#current_nominees' do
    let_it_be(:nominated_game) { create(:game) }

    before do
      create(:game_protocol_event, game: nominated_game, position: 2, kind: "nominate", actor_seat: 2, target_seats: [ 3 ])
      create(:game_protocol_event, game: nominated_game, position: 1, kind: "nominate", actor_seat: 1, target_seats: [ 5 ])
      create(:game_protocol_event, position: 1, kind: "nominate", actor_seat: 1, target_seats: [ 8 ])
    end

    it "replays this game's journal in position order" do
      expect(nominated_game.current_nominees).to eq([ 5, 3 ])
    end
  end

  describe '#overlay_phase' do
    context "with a game in progress" do
      let_it_be(:played_game) { create(:game) }

      before do
        create(:game_protocol_event, game: played_game, position: 2, kind: "vote_skipped")
        create(:game_protocol_event, game: played_game, position: 1, kind: "speaker", actor_seat: nil)
        create(:game_protocol_event, position: 3, kind: "night_closed", phase: "night")
      end

      it "replays this game's journal in position order" do
        expect(played_game.overlay_phase).to eq("night")
      end
    end

    context "with a game finished without a journal" do
      let_it_be(:finished_game) { create(:game, result: "draw") }

      it "is finished" do
        expect(finished_game.overlay_phase).to eq("finished")
      end
    end

    context "with the result reset after a finish" do
      let_it_be(:reopened_game) { create(:game) }

      before do
        create(:game_protocol_event, game: reopened_game, position: 1, kind: "vote_skipped")
        create(:game_protocol_event, game: reopened_game, position: 2, kind: "game_finished", phase: "night", metadata: { "result" => "draw" })
      end

      it "is where the game stopped" do
        expect(reopened_game.overlay_phase).to eq("night")
      end
    end
  end

  describe "#readable_journal" do
    let_it_be(:journal_game, reload: true) { create(:game) }
    let_it_be(:finish) { create(:game_protocol_event, game: journal_game, position: 2, kind: "game_finished", metadata: { "result" => "draw" }) }
    let_it_be(:note) { create(:game_protocol_event, game: journal_game, position: 1) }
    let_it_be(:other_game_event) { create(:game_protocol_event) }

    context "with a finished game" do
      before { journal_game.update!(result: "draw") }

      it "is the whole journal in order" do
        expect(journal_game.readable_journal).to eq([ note, finish ])
      end
    end

    context "with the result reset" do
      it "leaves the old finish out" do
        expect(journal_game.readable_journal).to eq([ note ])
      end
    end

    context "with the result set again" do
      before do
        journal_game.update!(result: "draw")
        journal_game.update!(result: "in_progress")
        journal_game.update!(result: "peace_victory")
      end

      it "has the finish again" do
        expect(journal_game.readable_journal).to eq([ note, finish ])
      end
    end
  end

  describe '#live_protocol_players' do
    let_it_be(:seated_game) { create(:game) }
    let_it_be(:first) { create(:player, name: "Первый") }
    let_it_be(:second) { create(:player, name: "Второй") }
    let_it_be(:dark_role) { create(:role) }
    let_it_be(:banned_seat) { create(:game_participation, game: seated_game, player: second, seat: 7, role: dark_role, status: "banned") }
    let_it_be(:roleless_seat) { create(:game_participation, game: seated_game, player: first, seat: 2, role: nil, role_code: nil) }
    let_it_be(:host_seat) { create(:game_participation, game: seated_game, player: create(:player, name: "Ведущий"), seat: 1, role: nil) }
    let_it_be(:unseated) { create(:game_participation, game: seated_game, player: create(:player), seat: nil) }
    let_it_be(:other_game_seat) { create(:game_participation, player: create(:player), seat: 1) }

    it "lists this game's seated players by seat with their role and status" do
      expect(seated_game.live_protocol_players).to eq([
        { seat: 1, name: "Ведущий", role_code: nil, status: "alive" },
        { seat: 2, name: "Первый", role_code: nil, status: "alive" },
        { seat: 7, name: "Второй", role_code: dark_role.code, status: "banned" }
      ])
    end
  end

  describe '#public_fouls' do
    let(:fouled_game) { create(:game, hide_roles: true) }
    let(:sanction) { ->(position, kind, seat, metadata = {}) { create(:game_protocol_event, game: fouled_game, position:, kind:, target_seats: [ seat ], metadata:) } }

    before do
      sanction.call(1, "foul", 3)
      sanction.call(2, "foul", 3)
      sanction.call(3, "tech", 3)
      sanction.call(4, "foul", 7)
      sanction.call(5, "sanction_cancelled", 7, { "sanction" => "foul" })
      sanction.call(6, "tech", 5)
      sanction.call(7, "tech", 5)
      sanction.call(8, "sanction_cancelled", 5, { "sanction" => "tech" })
      create(:game_protocol_event, position: 1, kind: "foul", target_seats: [ 9 ])
    end

    it "never counts below zero for a cancellation with nothing to cancel" do
      sanction.call(9, "sanction_cancelled", 8, { "sanction" => "foul" })

      expect(fouled_game.public_fouls).not_to have_key(8)
    end

    it "counts each seat's fouls and technical fouls, cancellations included, even with roles hidden" do
      expect(fouled_game.public_fouls).to eq(3 => { fouls: 2, tech: 1 }, 5 => { fouls: 0, tech: 1 })
    end
  end

  describe '#public_shots' do
    let(:shot_game) { create(:game, hide_roles:) }
    let(:hide_roles) { false }
    let(:night_event) { ->(position, kind, day, targets, metadata = {}) { create(:game_protocol_event, game: shot_game, position:, kind:, phase: "night", day_number: day, target_seats: targets, metadata:) } }

    before do
      create(:role, code: "mafia") unless Role.exists?(code: "mafia")
      create(:game_participation, game: shot_game, seat: 5, role_code: "mafia")
      night_event.call(3, "shot", 1, [ 5 ])
      night_event.call(1, "miss_shot", 0, [ 7 ], { "miss" => nil })
      night_event.call(2, "miss_shot", 0, [], { "miss" => "no_shot" })
      create(:game_protocol_event, kind: "shot", phase: "night", day_number: 0, target_seats: [ 9 ])
    end

    it "gives one entry per night of this game, a miss with no seat, the target's team" do
      expect(shot_game.public_shots).to eq([ { night: 1, target_seat: nil, team: nil }, { night: 2, target_seat: 5, team: "black" } ])
    end

    it "gives a target with a role outside the game's four no team" do
      create(:role, code: "maf") unless Role.exists?(code: "maf")
      create(:game_participation, game: shot_game, seat: 6, role_code: "maf")
      night_event.call(4, "shot", 2, [ 6 ])

      expect(shot_game.public_shots.last).to eq(night: 3, target_seat: 6, team: nil)
    end

    it "gives a civilian target the red team" do
      create(:role, code: "peace") unless Role.exists?(code: "peace")
      create(:game_participation, game: shot_game, seat: 6, role_code: "peace")
      night_event.call(4, "shot", 2, [ 6 ])

      expect(shot_game.public_shots.last).to eq(night: 3, target_seat: 6, team: "red")
    end

    context "when roles are hidden" do
      let(:hide_roles) { true }

      it "still gives the shots, since a kill is public, without the team" do
        expect(shot_game.public_shots).to eq([ { night: 1, target_seat: nil, team: nil }, { night: 2, target_seat: 5, team: nil } ])
      end
    end
  end

  describe '#public_checks' do
    let(:checked_game) { create(:game, hide_roles:, result:) }
    let(:hide_roles) { false }
    let(:result) { "in_progress" }

    before do
      create(:game_protocol_event, game: checked_game, position: 3, kind: "sheriff_check", phase: "night", day_number: 1, actor_seat: 2, target_seats: [ 4 ], metadata: { "result" => "black" })
      create(:game_protocol_event, game: checked_game, position: 1, kind: "don_check", phase: "night", day_number: 0, actor_seat: 1, target_seats: [ 2 ], metadata: { "result" => "sheriff" })
      create(:game_protocol_event, game: checked_game, position: 2, kind: "don_check", phase: "night", day_number: 1, actor_seat: 1, target_seats: [], metadata: { "result" => nil })
      create(:game_protocol_event, position: 1, kind: "don_check", phase: "night", day_number: 0, target_seats: [ 5 ], metadata: { "result" => "not_sheriff" })
    end

    before do
      create(:role, code: "mafia") unless Role.exists?(code: "mafia")
      create(:game_participation, game: checked_game, seat: 4, role_code: "mafia")
    end

    it "lists the checks of this game in order, a skipped check with no seat, with the target's team" do
      expect(checked_game.public_checks).to eq([
        { night: 1, kind: "don", target_seat: 2, result: "sheriff", team: nil },
        { night: 2, kind: "don", target_seat: nil, result: nil, team: nil },
        { night: 2, kind: "sheriff", target_seat: 4, result: "black", team: "black" }
      ])
    end

    context "when roles are hidden in a running game" do
      let(:hide_roles) { true }

      it "gives nothing" do
        expect(checked_game.public_checks).to eq([])
      end
    end

    context "when roles are hidden in a finished game" do
      let(:hide_roles) { true }
      let(:result) { "draw" }

      it "gives the checks" do
        expect(checked_game.public_checks.size).to eq(3)
      end
    end
  end

  describe '.finished' do
    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:draw_game) { create(:game, competition:, game_number: 1, result: "draw") }
    let_it_be(:running_game) { create(:game, competition:, game_number: 2, result: "in_progress") }

    it 'includes a draw' do
      expect(described_class.finished).to include(draw_game)
    end

    it 'excludes a game in progress' do
      expect(described_class.finished).not_to include(running_game)
    end
  end

  describe '#table_key' do
    context 'with a table number' do
      subject { build(:game, table_number: 3).table_key }

      it { is_expected.to eq(3) }
    end

    context 'without a table number' do
      subject { build(:game, table_number: nil).table_key }

      it { is_expected.to eq(1) }
    end
  end

  describe '.at_table' do
    let_it_be(:first_table) { create(:game, table_number: 1) }
    let_it_be(:no_table) { create(:game, table_number: nil) }
    let_it_be(:second_table) { create(:game, table_number: 2) }

    it 'counts a game without a table number as table 1' do
      expect(described_class.at_table(1)).to contain_exactly(first_table, no_table)
    end

    it 'keeps other tables to themselves' do
      expect(described_class.at_table(2)).to contain_exactly(second_table)
    end
  end

  describe '.last_number_at' do
    subject(:last_number) { described_class.last_number_at(competition_id: competition.id, played_on: day, table:) }

    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:other_competition) { create(:competition, :series) }
    let_it_be(:day) { Date.new(2026, 11, 3) }

    before_all do
      create(:game, competition:, played_on: day, table_number: 1, game_number: 3)
      create(:game, competition:, played_on: day, table_number: nil, game_number: 4)
      create(:game, competition:, played_on: day, table_number: 2, game_number: 7)
      create(:game, competition:, played_on: day - 1, table_number: 1, game_number: 9)
      create(:game, competition: other_competition, played_on: day, table_number: 1, game_number: 8)
    end

    context 'when the table is 1' do
      let(:table) { 1 }

      it 'takes the highest number of the day, counting games without a table' do
        expect(last_number).to eq(4)
      end
    end

    context 'when the table is 2' do
      let(:table) { 2 }

      it 'takes only that table' do
        expect(last_number).to eq(7)
      end
    end

    context 'when the table has no games that day' do
      let(:table) { 3 }

      it { is_expected.to be_nil }
    end
  end

  describe '.current_at_table' do
    subject(:current) { described_class.current_at_table(1) }

    let_it_be(:today) { Date.current }

    context 'with no games' do
      it { is_expected.to be_nil }
    end

    context 'with games in progress and finished today' do
      let_it_be(:finished) { create(:game, table_number: 1, played_on: today, result: "peace_victory", created_at: 1.minute.ago) }
      let_it_be(:older_running) { create(:game, table_number: 1, played_on: today, created_at: 3.hours.ago) }
      let_it_be(:newer_running) { create(:game, table_number: nil, played_on: today, created_at: 1.hour.ago) }

      it 'picks the most recently started game in progress' do
        expect(current).to eq(newer_running)
      end
    end

    context 'with only finished games today' do
      let_it_be(:earlier) { create(:game, table_number: 1, played_on: today, result: "draw", created_at: 2.hours.ago) }
      let_it_be(:latest) { create(:game, table_number: 1, played_on: today, result: "mafia_victory", created_at: 1.hour.ago) }

      it 'keeps the last game of the table' do
        expect(current).to eq(latest)
      end
    end

    context 'with a game saved first but started later' do
      let_it_be(:started_later) { create(:game, table_number: 1, played_on: today, created_at: 1.hour.ago) }
      let_it_be(:started_earlier) { create(:game, table_number: 1, played_on: today, created_at: 2.hours.ago) }

      it 'picks it by the start time, not the record order' do
        expect(current).to eq(started_later)
      end
    end

    context 'with games started at the same moment' do
      let_it_be(:moment) { 1.hour.ago }
      let_it_be(:first) { create(:game, table_number: 1, played_on: today, created_at: moment) }
      let_it_be(:second) { create(:game, table_number: 1, played_on: today, created_at: moment) }

      it 'breaks the tie by the later record' do
        expect(current).to eq(second)
      end
    end

    context 'with a game in progress from a past day' do
      let_it_be(:stale) { create(:game, table_number: 1, played_on: today - 1, created_at: 1.minute.ago) }
      let_it_be(:finished_today) { create(:game, table_number: 1, played_on: today, result: "draw", created_at: 1.hour.ago) }

      it 'ignores it' do
        expect(current).to eq(finished_today)
      end
    end

    context 'with an undated game in progress' do
      let_it_be(:undated) { create(:game, table_number: 1, played_on: nil) }

      it { is_expected.to be_nil }
    end

    context 'with a game today at another table' do
      let_it_be(:elsewhere) { create(:game, table_number: 2, played_on: today) }

      it { is_expected.to be_nil }
    end
  end

  describe 'neighbours in the competition' do
    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:other_competition) { create(:competition, :series) }
    # Created out of playing order, so the id alone never gives the expected order.
    let_it_be(:undated) { create(:game, competition:, played_on: nil, game_number: 1) }
    let_it_be(:second_day_table_two) { create(:game, competition:, played_on: Date.new(2026, 1, 2), game_number: 1, table_number: 2) }
    let_it_be(:first_day_second) { create(:game, competition:, played_on: Date.new(2026, 1, 1), game_number: 2, table_number: 1) }
    let_it_be(:second_day_table_one) { create(:game, competition:, played_on: Date.new(2026, 1, 2), game_number: 1, table_number: 1) }
    let_it_be(:first_day_first) { create(:game, competition:, played_on: Date.new(2026, 1, 1), game_number: 1, table_number: 2) }
    let_it_be(:elsewhere) { create(:game, competition: other_competition, played_on: Date.new(2026, 1, 1), game_number: 3) }

    context 'with the first game' do
      subject(:game) { first_day_first }

      it { expect(game.previous_in_competition).to be_nil }
      it { expect(game.next_in_competition).to eq(first_day_second) }
    end

    context 'with a game followed by a later day' do
      subject(:game) { first_day_second }

      it { expect(game.previous_in_competition).to eq(first_day_first) }
      it { expect(game.next_in_competition).to eq(second_day_table_one) }
    end

    context 'with two games of one date and number on different tables' do
      it { expect(second_day_table_one.previous_in_competition).to eq(first_day_second) }
      it { expect(second_day_table_one.next_in_competition).to eq(second_day_table_two) }
      it { expect(second_day_table_two.previous_in_competition).to eq(second_day_table_one) }
      it { expect(second_day_table_two.next_in_competition).to eq(undated) }
    end

    context 'with an undated game' do
      subject(:game) { undated }

      it { expect(game.previous_in_competition).to eq(second_day_table_two) }
      it { expect(game.next_in_competition).to be_nil }
    end

    context 'with the only game of a competition' do
      subject(:game) { elsewhere }

      it { expect(game.previous_in_competition).to be_nil }
      it { expect(game.next_in_competition).to be_nil }
    end

    context 'when asked for both neighbours' do
      subject(:game) { described_class.find(first_day_second.id) }

      let(:game_queries) do
        game
        queries = []
        subscription = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
          queries << payload[:sql] if payload[:sql].include?('"games"')
        end
        game.previous_in_competition
        game.next_in_competition
        ActiveSupport::Notifications.unsubscribe(subscription)
        queries
      end

      it 'plucks the order once and loads both neighbours in one query' do
        expect(game_queries.size).to eq(2)
      end
    end
  end

  describe 'table overlay broadcasts' do
    let(:stream) { ->(table) { TableOverlayChannel.stream_name(table) } }

    context 'when a game is created at a table' do
      it 'announces the table' do
        expect { create(:game, table_number: 2, played_on: Date.current) }.to have_broadcasted_to(stream.(2))
      end
    end

    context 'when a game is created without a table number' do
      it 'announces table 1' do
        expect { create(:game, table_number: nil, played_on: Date.current) }.to have_broadcasted_to(stream.(1))
      end
    end

    context 'with a saved game' do
      let!(:game) { create(:game, table_number: 2, played_on: Date.current) }

      it 'announces the old and the new table when the table changes' do
        expect { game.update!(table_number: 3) }
          .to have_broadcasted_to(stream.(2)).and have_broadcasted_to(stream.(3))
      end

      it 'announces the table when the result changes' do
        expect { game.update!(result: "draw") }.to have_broadcasted_to(stream.(2)).exactly(:once)
      end

      it 'announces the table when the date changes' do
        expect { game.update!(played_on: Date.current - 1) }.to have_broadcasted_to(stream.(2))
      end

      it 'stays quiet on other changes' do
        expect { game.update!(judge: "Другой судья") }.not_to have_broadcasted_to(stream.(2))
      end

      it 'announces the table when the game is deleted' do
        expect { game.destroy! }.to have_broadcasted_to(stream.(2))
      end
    end

    context 'with a saved game without a table number' do
      let!(:game) { create(:game, table_number: nil, played_on: Date.current) }

      it 'announces table 1 and the new table when a table number is set' do
        expect { game.update!(table_number: 2) }
          .to have_broadcasted_to(stream.(1)).and have_broadcasted_to(stream.(2))
      end
    end
  end

  describe '#replaced_state' do
    let(:game) { create(:game, result: "draw", hide_roles: true) }

    before do
      Game.where(id: game.id).update_all(result: "in_progress", judge: "Судья")
      game.update!(changes)
    end

    context 'when the save changes the result' do
      let(:changes) { { result: "mafia_victory" } }

      it 'is the row the save replaced, with what another request stored' do
        expect(game.replaced_state).to have_attributes(id: game.id, result: "in_progress", judge: "Судья")
      end
    end

    context 'when the save changes hide_roles' do
      let(:changes) { { hide_roles: false } }

      it 'is the row the save replaced, with what another request stored' do
        expect(game.replaced_state).to have_attributes(id: game.id, result: "in_progress", hide_roles: true)
      end
    end

    context 'when the save changes another field' do
      let(:changes) { { name: "Финал" } }

      it 'is nil' do
        expect(game.replaced_state).to be_nil
      end
    end
  end

  describe '#finishes_count' do
    let(:game) { create(:game) }
    let(:stored_count) { -> { described_class.find(game.id).finishes_count } }

    it 'starts at zero' do
      expect(stored_count.call).to eq(0)
    end

    it 'grows when the game is finished' do
      game.update!(result: "draw")
      expect(stored_count.call).to eq(1)
    end

    it 'keeps the finish once the result is reset' do
      game.update!(result: "draw")
      game.update!(result: "in_progress")
      expect(stored_count.call).to eq(1)
    end

    it 'grows with every finish' do
      %w[draw in_progress mafia_victory].each { |result| game.update!(result:) }
      expect(stored_count.call).to eq(2)
    end

    it 'stays when the result of a finished game is corrected' do
      %w[draw mafia_victory].each { |result| game.update!(result:) }
      expect(stored_count.call).to eq(1)
    end

    it 'stays when another field changes' do
      game.update!(hide_roles: true)
      expect(stored_count.call).to eq(0)
    end

    context 'when other requests finished the game and reset its result since this record was loaded' do
      before { %w[draw in_progress].each { |result| described_class.find(game.id).update!(result:) } }

      it 'counts from what is stored' do
        game.update!(result: "peace_victory")
        expect(stored_count.call).to eq(2)
      end
    end

    context 'when another request reset the result since this record was loaded finished' do
      let(:game) { create(:game, result: "draw") }

      before { described_class.find(game.id).update!(result: "in_progress") }

      it 'counts nothing for another reset' do
        game.update!(result: "in_progress")
        expect(stored_count.call).to eq(0)
      end
    end

    context 'when another request finished the game since this record was loaded' do
      before { described_class.find(game.id).update!(result: "draw") }

      it 'takes the next result for a correction' do
        game.update!(result: "peace_victory")
        expect(stored_count.call).to eq(1)
      end
    end
  end

  # A request caches its queries, and a write on another connection does not clear them.
  describe 'the stored state and the query cache' do
    let(:game) { create(:game, result: "draw", hide_roles: true) }
    let(:seen) { [] }
    let(:write_elsewhere) { -> { described_class.connection.raw_connection.execute("UPDATE games SET judge = 'Судья' WHERE id = #{game.id}") } }
    let(:in_request) do
      lambda do |&block|
        described_class.cache do
          described_class.find(game.id)
          write_elsewhere.call
          block.call
        end
      end
    end

    it 'yields the row as stored, not as cached' do
      in_request.call { game.with_stored_state { |stored| seen << stored.judge } }
      expect(seen).to eq([ "Судья" ])
    end

    context 'with a seat another connection changes' do
      let!(:participation) { create(:game_participation, game:, seat: 1, role_code: nil) }
      let(:write_elsewhere) do
        lambda do
          described_class.find(game.id).game_participations.to_a
          described_class.connection.raw_connection.execute("UPDATE game_participations SET notes = 'Пометка' WHERE id = #{participation.id}")
        end
      end

      it 'reads the records of the yielded game as stored, not as cached' do
        in_request.call { game.with_stored_state { |stored| seen.concat(stored.game_participations.map(&:notes)) } }
        expect(seen).to eq([ "Пометка" ])
      end
    end

    it 'remembers the replaced row as stored, not as cached' do
      in_request.call { game.update!(hide_roles: false) }
      expect(game.replaced_state.judge).to eq("Судья")
    end
  end

  describe '#with_stored_state' do
    let(:game) { create(:game, result: "draw").tap { |game| Game.where(id: game.id).update_all(result: "in_progress") } }
    let(:seen) { [] }
    let(:open_transactions) { -> { described_class.connection.open_transactions } }

    it 'yields the game as stored' do
      expect { |block| game.with_stored_state(&block) }.to yield_with_args(have_attributes(id: game.id, result: "in_progress"))
    end

    it 'returns what the block returns' do
      expect(game.with_stored_state(&:result)).to eq("in_progress")
    end

    it 'leaves the record itself alone' do
      expect { game.with_stored_state { nil } }.not_to change(game, :result).from("draw")
    end

    it 'holds a transaction, which keeps other writers out, while the block runs' do
      game.with_stored_state { seen << open_transactions.call }
      expect(seen).to eq([ open_transactions.call + 1 ])
    end
  end

  describe '#unfinished_from_past_day?' do
    subject { build(:game, played_on:, result:).unfinished_from_past_day? }

    context 'when in progress from yesterday' do
      let(:played_on) { Date.current - 1 }
      let(:result) { "in_progress" }

      it { is_expected.to be(true) }
    end

    context 'when in progress today' do
      let(:played_on) { Date.current }
      let(:result) { "in_progress" }

      it { is_expected.to be(false) }
    end

    context 'when in progress without a date' do
      let(:played_on) { nil }
      let(:result) { "in_progress" }

      it { is_expected.to be(false) }
    end

    context 'when finished yesterday' do
      let(:played_on) { Date.current - 1 }
      let(:result) { "draw" }

      it { is_expected.to be(false) }
    end
  end

  describe '.unfinished_from_past_day' do
    let_it_be(:stale) { create(:game, played_on: Date.current - 1) }
    let_it_be(:running_today) { create(:game, played_on: Date.current) }
    let_it_be(:finished_yesterday) { create(:game, played_on: Date.current - 1, result: "draw") }
    let_it_be(:undated) { create(:game, played_on: nil) }

    it 'lists only games in progress from a past day' do
      expect(described_class.unfinished_from_past_day).to contain_exactly(stale)
    end
  end

  describe '.played_today' do
    let_it_be(:today) { create(:game, played_on: Date.current) }
    let_it_be(:finished_today) { create(:game, played_on: Date.current, result: "draw") }
    let_it_be(:yesterday) { create(:game, played_on: Date.current - 1) }
    let_it_be(:tomorrow) { create(:game, played_on: Date.current + 1) }
    let_it_be(:undated) { create(:game, played_on: nil) }

    it 'lists the games played today, whatever their result' do
      expect(described_class.played_today).to contain_exactly(today, finished_today)
    end
  end

  describe '.by_day_and_table' do
    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:other_competition) { create(:competition, :series) }
    let_it_be(:day) { Date.new(2026, 12, 2) }
    let_it_be(:undated) { create(:game, competition:, played_on: nil, table_number: 1, game_number: 1) }
    let_it_be(:second_table) { create(:game, competition:, played_on: day, table_number: 2, game_number: 1) }
    let_it_be(:no_table) { create(:game, competition:, played_on: day, table_number: nil, game_number: 4) }
    let_it_be(:first_table_later) { create(:game, competition: other_competition, played_on: day, table_number: 1, game_number: 3) }
    let_it_be(:first_table) { create(:game, competition:, played_on: day, table_number: 1, game_number: 3) }
    let_it_be(:day_before) { create(:game, competition:, played_on: day - 1, table_number: 3, game_number: 9) }

    it 'sorts by day, table (blank as table 1), game number and id, undated games last' do
      expect(described_class.by_day_and_table).to eq([ day_before, first_table_later, first_table, no_table, second_table, undated ])
    end
  end

  describe '#seated_participations' do
    let_it_be(:game) { create(:game) }
    let_it_be(:seventh) { create(:game_participation, game:, seat: 7) }
    let_it_be(:unseated) { create(:game_participation, game:, seat: nil) }
    let_it_be(:first) { create(:game_participation, game:, seat: 1) }
    let_it_be(:other_game_seat) { create(:game_participation, seat: 2) }

    it "lists this game's seated participations by seat" do
      expect(game.seated_participations).to eq([ first, seventh ])
    end

    it 'loads the players with them' do
      expect(game.seated_participations.map { |participation| participation.association(:player) }).to all(be_loaded)
    end
  end

  describe ".winning_role?" do
    subject(:winning) { described_class.winning_role?(result, role_code) }

    {
      "peace_victory" => { "peace" => true, "sheriff" => true, "mafia" => false, "don" => false },
      "mafia_victory" => { "peace" => false, "sheriff" => false, "mafia" => true, "don" => true },
      "draw" => { "peace" => false, "sheriff" => false, "mafia" => false, "don" => false },
      "in_progress" => { "peace" => false, "sheriff" => false, "mafia" => false, "don" => false }
    }.each do |game_result, roles|
      context "when the result is #{game_result}" do
        let(:result) { game_result }

        roles.each do |code, won|
          context "with the #{code} role" do
            let(:role_code) { code }

            it { is_expected.to be(won) }
          end
        end

        context "without a role" do
          let(:role_code) { nil }

          it { is_expected.to be(false) }
        end

        context "with a role outside both teams" do
          let(:role_code) { "maniac" }

          it { is_expected.to be(false) }
        end
      end
    end
  end

  describe ".winning_role_codes" do
    it "names the town's roles for a town win" do
      expect(described_class.winning_role_codes("peace_victory")).to contain_exactly("peace", "sheriff")
    end

    it "names the mafia's roles for a mafia win" do
      expect(described_class.winning_role_codes("mafia_victory")).to contain_exactly("mafia", "don")
    end

    it "names none for a draw" do
      expect(described_class.winning_role_codes("draw")).to be_empty
    end

    it "names none for a game in progress" do
      expect(described_class.winning_role_codes("in_progress")).to be_empty
    end
  end

  describe '.for_competition' do
    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:other_competition) { create(:competition, :series) }
    let_it_be(:game_in_comp) { create(:game, competition: competition) }
    let_it_be(:game_in_other) { create(:game, competition: other_competition) }

    it 'returns games for the given competition' do
      expect(described_class.for_competition(competition)).to include(game_in_comp)
      expect(described_class.for_competition(competition)).not_to include(game_in_other)
    end
  end

  describe '.ordered' do
    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:second) { create(:game, competition: competition, played_on: Date.new(2026, 1, 1), game_number: 2) }
    let_it_be(:first) { create(:game, competition: competition, played_on: Date.new(2026, 1, 1), game_number: 1) }
    let_it_be(:third) { create(:game, competition: competition, played_on: Date.new(2026, 1, 2), game_number: 3) }

    it 'orders by played_on, game_number ascending' do
      expect(described_class.ordered).to eq([ first, second, third ])
    end
  end

  describe '#full_name' do
    let_it_be(:parent) { create(:competition, :season, name: "Сезон 1") }
    let_it_be(:child) { create(:competition, :series, name: "Серия 2", parent: parent) }

    context 'when all fields are present' do
      let(:game) { build(:game, competition: child, played_on: Date.new(2026, 1, 15), game_number: 3, name: "Финал") }

      it 'includes all parts from competition hierarchy' do
        expect(game.full_name).to eq("2026-01-15 Сезон 1 Серия 2 Игра 3 Финал")
      end
    end

    context 'when played_on is nil' do
      let(:game) { build(:game, competition: child, played_on: nil, game_number: 3, name: "Финал") }

      it 'omits played_on' do
        expect(game.full_name).to eq("Сезон 1 Серия 2 Игра 3 Финал")
      end
    end

    context 'when name is nil' do
      let(:game) { build(:game, competition: child, played_on: Date.new(2026, 1, 15), game_number: 3, name: nil) }

      it 'omits name' do
        expect(game.full_name).to eq("2026-01-15 Сезон 1 Серия 2 Игра 3")
      end
    end

    context 'when competition has no parent' do
      let_it_be(:root) { create(:competition, :season, name: "Турнир") }
      let(:game) { build(:game, competition: root, played_on: nil, game_number: 1, name: nil) }

      it 'shows only competition name and game number' do
        expect(game.full_name).to eq("Турнир Игра 1")
      end
    end
  end

  describe '#in_season_name' do
    let_it_be(:parent) { create(:competition, :season, name: "Сезон 3") }
    let_it_be(:child) { create(:competition, :series, name: "Серия 5", parent: parent) }
    let(:game) { build(:game, competition: child, game_number: 5) }

    it 'returns competition name and game number' do
      expect(game.in_season_name).to eq("Серия 5 Игра 5")
    end

    context 'when competition has no parent' do
      let_it_be(:root) { create(:competition, :season, name: "Кубок") }
      let(:game) { build(:game, competition: root, game_number: 2) }

      it 'returns competition name and game number' do
        expect(game.in_season_name).to eq("Кубок Игра 2")
      end
    end
  end

  describe "slug" do
    describe "generation" do
      let_it_be(:season) { create(:competition, :season, slug: "season-3") }
      let_it_be(:series) { create(:competition, :series, slug: "season-3-series-1", parent: season) }

      it "generates slug from competition slug and game number" do
        game = create(:game, competition: series, game_number: 7)
        expect(game.slug).to eq("season-3-series-1-game-7")
      end

      it "appends hex tail on collision" do
        create(:game, competition: series, game_number: 10, slug: "season-3-series-1-game-11")
        game = build(:game, competition: series, game_number: 11)
        game.valid?
        expect(game.slug).to start_with("season-3-series-1-game-11-")
        expect(game.slug.length).to eq("season-3-series-1-game-11-".length + 4)
      end

      it "does not change slug when game_number is updated" do
        game = create(:game, competition: series, game_number: 8)
        original_slug = game.slug
        game.update!(game_number: 99)
        expect(game.slug).to eq(original_slug)
      end
    end

    describe "#to_param" do
      let_it_be(:season) { create(:competition, :season, slug: "season-4") }
      let_it_be(:series) { create(:competition, :series, slug: "season-4-series-2", parent: season) }

      it "returns the slug" do
        game = create(:game, competition: series, game_number: 5)
        expect(game.to_param).to eq("season-4-series-2-game-5")
      end
    end
  end
end
