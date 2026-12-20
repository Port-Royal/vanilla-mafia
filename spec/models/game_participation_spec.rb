require 'rails_helper'

RSpec.describe GameParticipation, type: :model do
  describe 'associations' do
    it { is_expected.to belong_to(:game) }
    it { is_expected.to belong_to(:player) }
    it { is_expected.to belong_to(:role).with_foreign_key(:role_code).with_primary_key(:code).optional }
  end

  describe 'validations' do
    subject { build(:game_participation) }

    it { is_expected.to validate_uniqueness_of(:player_id).scoped_to(:game_id) }
    it { is_expected.to validate_numericality_of(:plus).allow_nil }
    it { is_expected.to validate_numericality_of(:minus).is_greater_than_or_equal_to(0).allow_nil }
    it { is_expected.to validate_numericality_of(:best_move).allow_nil }
    it { is_expected.to validate_numericality_of(:seat).only_integer.allow_nil }
    it { is_expected.to validate_uniqueness_of(:seat).scoped_to(:game_id).allow_nil }

    context "when minus is negative" do
      subject(:participation) { build(:game_participation, minus: -0.1) }

      it "is invalid" do
        expect(participation).not_to be_valid
      end
    end

    context "when minus is zero" do
      subject(:participation) { build(:game_participation, minus: 0) }

      it "is valid" do
        expect(participation).to be_valid
      end
    end

    context "when seat is within valid range" do
      it "is valid with seat 1" do
        subject.seat = 1
        subject.validate
        expect(subject.errors[:seat]).to be_empty
      end

      it "is valid with seat 10" do
        subject.seat = 10
        subject.validate
        expect(subject.errors[:seat]).to be_empty
      end
    end

    context "when the role code names no role" do
      subject(:participation) { build(:game_participation, role: nil, role_code: "nope") }

      before { participation.validate }

      it "is invalid with the code in the message" do
        expect(participation.errors.full_messages).to eq([ "Роль «nope» не найдена" ])
      end

      it "has an English message" do
        expect(I18n.with_locale(:en) { participation.errors.full_messages }).to eq([ "Role “nope” does not exist" ])
      end
    end

    # The association caches the role it loaded: a new code must be looked up, not answered from the cache.
    context "when the loaded role's code is changed to one that names no role" do
      subject(:participation) { create(:game_participation).tap(&:role) }

      before { participation.role_code = "nope" }

      it "is invalid" do
        expect(participation).not_to be_valid
      end
    end

    context "when the role code names a role" do
      subject(:participation) { build(:game_participation, role: nil, role_code: create(:role).code) }

      it "is valid" do
        expect(participation).to be_valid
      end
    end

    context "when the role code is blank" do
      subject(:participation) { build(:game_participation, role: nil, role_code: "") }

      it "is valid" do
        expect(participation).to be_valid
      end
    end

    context "when the stored role code is not changed" do
      subject(:participation) { described_class.find(stored.id) }

      let!(:stored) { create(:game_participation) }
      let(:sql) { [] }

      before do
        participation
        ActiveSupport::Notifications.subscribed(->(*, payload) { sql << payload[:sql] }, "sql.active_record") do
          participation.update!(plus: 1)
        end
      end

      it "does not look the role up" do
        expect(sql.grep(/FROM "roles"/)).to be_empty
      end
    end

    context "when seat is out of range" do
      it "is invalid with seat 0" do
        subject.seat = 0
        subject.validate
        expect(subject.errors[:seat]).to be_present
      end

      it "is invalid with seat 11" do
        subject.seat = 11
        subject.validate
        expect(subject.errors[:seat]).to be_present
      end
    end
  end

  describe "best move seats" do
    subject(:participation) { build(:game_participation, seat: 1, best_move_seats: seats) }

    context "with seats from the protocol form" do
      let(:seats) { [ "3", "", "9" ] }

      it "keeps the named seats as integers" do
        expect(participation.best_move_seats).to eq([ 3, 9 ])
      end
    end

    context "with integer seats" do
      let(:seats) { [ 2, 4 ] }

      it "keeps them" do
        expect(participation.best_move_seats).to eq([ 2, 4 ])
      end
    end

    context "with only blank seats" do
      let(:seats) { [ "", "" ] }

      it "stores nothing" do
        expect(participation.best_move_seats).to be_nil
      end
    end

    context "with a zero-padded seat" do
      let(:seats) { [ "08" ] }

      it "reads it as a decimal seat" do
        expect(participation.best_move_seats).to eq([ 8 ])
      end
    end

    context "with a non-numeric seat" do
      let(:seats) { [ "x" ] }

      before { participation.validate }

      it "is invalid" do
        expect(participation.errors).to be_of_kind(:best_move_seats, :invalid)
      end
    end

    context "when naming the player's own seat" do
      let(:seats) { [ 1, 5 ] }

      before { participation.validate }

      it "is invalid" do
        expect(participation.errors).to be_of_kind(:best_move_seats, :own_seat)
      end
    end

    context "when not given" do
      let(:seats) { nil }

      it { is_expected.to be_valid }
    end
  end

  describe "status enum" do
    it "defines the expected mapping" do
      expect(described_class.statuses).to eq(
        "alive" => 0,
        "killed_by_mafia" => 1,
        "voted_out" => 2,
        "banned" => 3
      )
    end

    it "defaults new records to alive" do
      expect(described_class.new.status).to eq("alive")
    end

    it "exposes predicate methods" do
      participation = described_class.new(status: :killed_by_mafia)
      expect(participation).to be_killed_by_mafia
      expect(participation).not_to be_alive
    end

    it "raises on unknown statuses" do
      expect { described_class.new(status: :vaporized) }.to raise_error(ArgumentError)
    end
  end

  describe '#total' do
    context 'when plus and minus are present' do
      let(:participation) { build(:game_participation, plus: 3, minus: 1) }

      it 'returns plus minus minus' do
        expect(participation.total).to eq(2)
      end
    end

    context 'when plus is nil' do
      let(:participation) { build(:game_participation, plus: nil, minus: 2) }

      it 'treats nil plus as zero' do
        expect(participation.total).to eq(-2)
      end
    end

    context 'when minus is nil' do
      let(:participation) { build(:game_participation, plus: 5, minus: nil) }

      it 'treats nil minus as zero' do
        expect(participation.total).to eq(5)
      end
    end

    context 'when both are nil' do
      let(:participation) { build(:game_participation, plus: nil, minus: nil) }

      it 'returns zero' do
        expect(participation.total).to eq(0)
      end
    end

    context 'when best_move is present' do
      let(:participation) { build(:game_participation, plus: 3, minus: 1, best_move: 0.5) }

      it 'includes best_move in the total' do
        expect(participation.total).to eq(2.5)
      end
    end

    context 'when best_move is nil' do
      let(:participation) { build(:game_participation, plus: 3, minus: 1, best_move: nil) }

      it 'treats nil best_move as zero' do
        expect(participation.total).to eq(2)
      end
    end
  end

  describe '#result' do
    let(:game) { build(:game, result: game_result) }
    let(:participation) { build(:game_participation, game:, role_code: role_code) }

    context 'when game is in progress' do
      let(:game_result) { "in_progress" }
      let(:role_code) { "peace" }

      it 'returns nil' do
        expect(participation.result).to be_nil
      end
    end

    context 'when role_code is blank' do
      let(:game_result) { "peace_victory" }
      let(:role_code) { nil }

      it 'returns nil' do
        expect(participation.result).to be_nil
      end
    end

    context 'when peaceful team wins' do
      let(:game_result) { "peace_victory" }

      context 'when player is peace' do
        let(:role_code) { "peace" }

        it 'returns win' do
          expect(participation.result).to eq("win")
        end
      end

      context 'when player is sheriff' do
        let(:role_code) { "sheriff" }

        it 'returns win' do
          expect(participation.result).to eq("win")
        end
      end

      context 'when player is mafia' do
        let(:role_code) { "mafia" }

        it 'returns lose' do
          expect(participation.result).to eq("lose")
        end
      end

      context 'when player is don' do
        let(:role_code) { "don" }

        it 'returns lose' do
          expect(participation.result).to eq("lose")
        end
      end
    end

    context 'when game is a draw' do
      let(:game_result) { "draw" }

      %w[peace sheriff mafia don].each do |code|
        context "when player is #{code}" do
          let(:role_code) { code }

          it 'returns draw' do
            expect(participation.result).to eq("draw")
          end
        end
      end

      context 'when role_code is blank' do
        let(:role_code) { nil }

        it 'returns nil' do
          expect(participation.result).to be_nil
        end
      end
    end

    context 'when mafia wins' do
      let(:game_result) { "mafia_victory" }

      context 'when player is mafia' do
        let(:role_code) { "mafia" }

        it 'returns win' do
          expect(participation.result).to eq("win")
        end
      end

      context 'when player is don' do
        let(:role_code) { "don" }

        it 'returns win' do
          expect(participation.result).to eq("win")
        end
      end

      context 'when player is peace' do
        let(:role_code) { "peace" }

        it 'returns lose' do
          expect(participation.result).to eq("lose")
        end
      end

      context 'when player is sheriff' do
        let(:role_code) { "sheriff" }

        it 'returns lose' do
          expect(participation.result).to eq("lose")
        end
      end
    end
  end

  describe "#won?" do
    subject(:participation) { build(:game_participation, game: build(:game, result: game_result), role_code:) }

    context "when the town won and the player is the sheriff" do
      let(:game_result) { "peace_victory" }
      let(:role_code) { "sheriff" }

      it { is_expected.to be_won }
    end

    context "when the town won and the player is the don" do
      let(:game_result) { "peace_victory" }
      let(:role_code) { "don" }

      it { is_expected.not_to be_won }
    end

    context "when the mafia won and the player is mafia" do
      let(:game_result) { "mafia_victory" }
      let(:role_code) { "mafia" }

      it { is_expected.to be_won }
    end

    context "when the game is a draw" do
      let(:game_result) { "draw" }
      let(:role_code) { "peace" }

      it { is_expected.not_to be_won }
    end

    context "when the game is in progress" do
      let(:game_result) { "in_progress" }
      let(:role_code) { "mafia" }

      it { is_expected.not_to be_won }
    end

    context "when the role is unknown" do
      let(:game_result) { "peace_victory" }
      let(:role_code) { nil }

      it { is_expected.not_to be_won }
    end
  end

  # The SQL twin of #won?: aggregations count wins with it, so both must agree on every result and role.
  describe ".won" do
    let_it_be(:roles) { %w[peace sheriff mafia don].index_with { |code| create(:role, code:) } }
    let_it_be(:participations) do
      %w[peace_victory mafia_victory draw in_progress].flat_map do |result|
        game = create(:game, result:)
        roles.values.map { |role| create(:game_participation, game:, role:) } +
          [ create(:game_participation, game:, role: nil) ]
      end
    end

    it "returns the participations #won? calls wins" do
      expect(described_class.won).to match_array(participations.select(&:won?))
    end

    it "returns the winning team of each finished game" do
      expect(described_class.won.map { |participation| [ participation.game.result, participation.role_code ] })
        .to contain_exactly(%w[peace_victory peace], %w[peace_victory sheriff], %w[mafia_victory mafia],
                            %w[mafia_victory don])
    end
  end
end
