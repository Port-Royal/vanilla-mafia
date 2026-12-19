require 'rails_helper'

RSpec.describe Player, type: :model do
  describe 'associations' do
    it { is_expected.to have_many(:game_participations).dependent(:restrict_with_error) }
    it { is_expected.to have_many(:games).through(:game_participations) }
    it { is_expected.to have_many(:player_awards).dependent(:destroy) }
    it { is_expected.to have_many(:awards).through(:player_awards) }
    it { is_expected.to have_many(:player_claims).dependent(:destroy) }
    it { is_expected.to have_many(:breakdown_seats).dependent(:nullify) }
    it { is_expected.to have_many(:telegram_authors).dependent(:nullify) }
    it { is_expected.to have_one(:user) }
  end

  describe 'validations' do
    subject { create(:player) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_uniqueness_of(:name) }
  end

  describe "photo attachment" do
    let(:player) { build(:player) }

    context "with an allowed content type" do
      before do
        player.photo.attach(io: StringIO.new("p"), filename: "p.jpg", content_type: "image/jpeg")
      end

      it "is valid" do
        expect(player).to be_valid
      end
    end

    context "with a disallowed content type" do
      before do
        player.photo.attach(io: StringIO.new("p"), filename: "p.gif", content_type: "image/gif")
      end

      it "is invalid" do
        expect(player).not_to be_valid
        expect(player.errors[:photo]).to include(I18n.t("errors.messages.content_type"))
      end
    end

    context "when over the size limit" do
      before do
        blob = ActiveStorage::Blob.create_and_upload!(
          io: StringIO.new("x"),
          filename: "big.jpg",
          content_type: "image/jpeg"
        )
        blob.update_columns(byte_size: Player::MAX_PHOTO_SIZE + 1)
        player.photo.attach(blob)
      end

      it "is invalid" do
        expect(player).not_to be_valid
        expect(player.errors[:photo]).to include(
          I18n.t("errors.messages.file_size", count: Player::MAX_PHOTO_SIZE / 1.megabyte)
        )
      end
    end
  end

  describe '#claimed?' do
    context 'when player has a user' do
      let(:player) { create(:player) }

      before { create(:user, player: player) }

      it 'returns true' do
        expect(player.claimed?).to be true
      end
    end

    context 'when player has no user' do
      let(:player) { build(:player) }

      it 'returns false' do
        expect(player.claimed?).to be false
      end
    end
  end

  describe '#claimed_by?' do
    let(:player) { create(:player) }
    let(:user) { create(:user, player: player) }

    context 'when the given user is the claiming user' do
      it 'returns true' do
        expect(player.claimed_by?(user)).to be true
      end
    end

    context 'when the given user is a different user' do
      let(:other_user) { create(:user) }

      it 'returns false' do
        expect(player.claimed_by?(other_user)).to be false
      end
    end
  end

  describe "destroying a claimed player" do
    let!(:player) { create(:player) }
    let!(:user) { create(:user, :judge, player:) }
    let!(:active) { create(:api_token, user:) }
    let!(:foreign) { create(:api_token) }

    context "when the player is destroyed" do
      before { player.destroy! }

      it "unlinks the user" do
        expect(user.reload.player_id).to be_nil
      end

      it "revokes the active tokens of the user" do
        expect(active.reload.revoked_at).to be_within(5.seconds).of(Time.current)
      end

      it "keeps the tokens of other users active" do
        expect(foreign.reload.revoked_at).to be_nil
      end
    end

    context "when the user would fail validation" do
      before do
        user.update_column(:locale, "xx")
        player.destroy!
      end

      it "still destroys the player" do
        expect(described_class.exists?(player.id)).to be(false)
      end

      it "still revokes the active tokens of the user" do
        expect(active.reload.revoked_at).to be_present
      end
    end

    context "when the player has games and cannot be destroyed" do
      before do
        create(:game_participation, player:)
        player.destroy
      end

      it "keeps the player" do
        expect(described_class.exists?(player.id)).to be(true)
      end

      it "keeps the user linked" do
        expect(user.reload.player_id).to eq(player.id)
      end

      it "keeps the tokens active" do
        expect(active.reload.revoked_at).to be_nil
      end
    end

    context "when the delete fails after the user is unlinked" do
      before do
        allow(player).to receive(:destroy_row).and_raise(ActiveRecord::InvalidForeignKey)
      end

      it "raises the error" do
        expect { player.destroy }.to raise_error(ActiveRecord::InvalidForeignKey)
      end

      context "once the destroy has been rolled back" do
        before do
          player.destroy
        rescue ActiveRecord::InvalidForeignKey
          nil
        end

        it "keeps the player" do
          expect(described_class.exists?(player.id)).to be(true)
        end

        it "keeps the user linked" do
          expect(user.reload.player_id).to eq(player.id)
        end

        it "keeps the tokens active" do
          expect(active.reload.revoked_at).to be_nil
        end
      end
    end
  end

  describe "destroying an unclaimed player" do
    let!(:player) { create(:player) }

    it "destroys the player" do
      expect { player.destroy! }.to change(described_class, :count).by(-1)
    end
  end

  describe "destroying a player linked to a Telegram author" do
    let!(:player) { create(:player) }
    let!(:telegram_author) { create(:telegram_author, player:) }

    it "destroys the player" do
      expect { player.destroy! }.to change(described_class, :count).by(-1)
    end

    it "keeps the Telegram author" do
      expect { player.destroy! }.not_to change(TelegramAuthor, :count)
    end

    it "unlinks the Telegram author from the player" do
      expect { player.destroy! }.to change { telegram_author.reload.player_id }.from(player.id).to(nil)
    end
  end

  describe ".by_last_game" do
    let_it_be(:competition) { create(:competition, :series) }
    let_it_be(:recent_game) { create(:game, competition:, played_on: Date.new(2026, 12, 1)) }
    let_it_be(:older_game) { create(:game, competition:, played_on: Date.new(2026, 3, 1)) }
    let_it_be(:undated_game) { create(:game, competition:, played_on: nil) }
    let_it_be(:future_game) { create(:game, competition:, played_on: Date.current + 30) }

    # Each tie is created against name order, so an id or rowid order would fail the expectation.
    let_it_be(:recent_tie) { create(:player, name: "Галина") }
    let_it_be(:never_played) { create(:player, name: "Аркадий") }
    let_it_be(:undated_only) { create(:player, name: "Анна") }
    let_it_be(:upcoming) { create(:player, name: "Ева") }
    let_it_be(:veteran) { create(:player, name: "Борис") }
    let_it_be(:regular) { create(:player, name: "Вера") }
    let_it_be(:future_only) { create(:player, name: "Яна") }

    let(:expected_order) { [ veteran, recent_tie, regular, upcoming, undated_only, never_played, future_only ] }

    before_all do
      # Борис played long ago and recently: his last game decides, not his first.
      create(:game_participation, player: veteran, game: older_game)
      create(:game_participation, player: veteran, game: recent_game)
      create(:game_participation, player: recent_tie, game: recent_game)
      create(:game_participation, player: regular, game: older_game)
      create(:game_participation, player: regular, game: undated_game)
      create(:game_participation, player: undated_only, game: undated_game)
      # Ева is booked for a game yet to come: only her past game counts.
      create(:game_participation, player: upcoming, game: older_game)
      create(:game_participation, player: upcoming, game: future_game)
      create(:game_participation, player: future_only, game: future_game)
    end

    it "puts the most recent players first, then older ones, then those without a past dated game, ties by name" do
      expect(described_class.by_last_game).to eq(expected_order)
    end

    it "lists every player once" do
      expect(described_class.by_last_game.count).to eq(7)
    end

    it "can be reversed" do
      expect(described_class.by_last_game.reverse_order).to eq(expected_order.reverse)
    end

    it "finds the last player in the order" do
      expect(described_class.by_last_game.last).to eq(future_only)
    end

    context "when combined with the aggregated stats" do
      it "keeps the stats query working" do
        expect(described_class.with_aggregated_stats.by_last_game.map(&:name)).to eq(%w[Борис Галина Вера Ева Анна Яна])
      end
    end
  end

  describe '.ordered' do
    let_it_be(:charlie) { create(:player, name: 'Charlie', position: 2) }
    let_it_be(:alice) { create(:player, name: 'Alice', position: 1) }
    let_it_be(:bob) { create(:player, name: 'Bob', position: 1) }

    it 'orders by position ascending then name ascending' do
      expect(described_class.ordered).to eq([ alice, bob, charlie ])
    end
  end

  # Every game below is a town win: a peace card won it, a mafia card lost it.
  let_it_be(:peace) { create(:role, code: "peace") }
  let_it_be(:mafia) { create(:role, code: "mafia") }

  describe '.ranked' do
    context 'when players have different stats' do
      let_it_be(:alice) { create(:player, name: 'Alice') }
      let_it_be(:bob) { create(:player, name: 'Bob') }
      let_it_be(:charlie) { create(:player, name: 'Charlie') }
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:game1) { create(:game, competition: competition, game_number: 1, result: "peace_victory") }
      let_it_be(:game2) { create(:game, competition: competition, game_number: 2, result: "peace_victory") }

      before do
        # Alice: total_rating=2, wins=1, games=1
        create(:game_participation, player: alice, game: game1, plus: 3, minus: 1, role: peace)
        # Bob: total_rating=2, wins=1, games=2
        create(:game_participation, player: bob, game: game1, plus: 1, minus: 0, role: peace)
        create(:game_participation, player: bob, game: game2, plus: 1, minus: 0, role: mafia)
        # Charlie: total_rating=5, wins=1, games=1
        create(:game_participation, player: charlie, game: game2, plus: 5, minus: 0, role: peace)
      end

      it 'orders by total_rating DESC, wins_count DESC, games_count DESC, name ASC' do
        result = Player.with_stats_for_competition(competition).ranked

        expect(result.map(&:name)).to eq(%w[Charlie Bob Alice])
      end
    end

    context 'when players have equal totals' do
      let_it_be(:alice) { create(:player, name: 'Alice') }
      let_it_be(:bob) { create(:player, name: 'Bob') }
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:game) { create(:game, competition: competition, game_number: 1, result: "peace_victory") }

      before do
        create(:game_participation, player: alice, game: game, plus: 2, minus: 0, role: peace)
        create(:game_participation, player: bob, game: game, plus: 2, minus: 0, role: peace)
      end

      it 'breaks ties on name ascending' do
        result = Player.with_stats_for_competition(competition).ranked

        expect(result.map(&:name)).to eq(%w[Alice Bob])
      end
    end
  end

  describe '.with_stats_for_competition' do
    context 'when player has games in the competition' do
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:player) { create(:player) }
      let_it_be(:game1) { create(:game, competition: competition, game_number: 1, result: "peace_victory") }
      let_it_be(:game2) { create(:game, competition: competition, game_number: 2, result: "peace_victory") }

      before do
        create(:game_participation, player: player, game: game1, plus: 3, minus: 1, role: peace)
        create(:game_participation, player: player, game: game2, plus: 2, minus: 0, role: mafia)
      end

      it 'returns games_count, wins_count, and total_rating' do
        result = Player.with_stats_for_competition(competition).find(player.id)

        expect(result.games_count).to eq(2)
        expect(result.wins_count).to eq(1)
        expect(result.total_rating).to eq(4)
      end
    end

    context 'when competition has child competitions' do
      let_it_be(:parent) { create(:competition, :season) }
      let_it_be(:child1) { create(:competition, :series, parent: parent) }
      let_it_be(:child2) { create(:competition, :series, parent: parent) }
      let_it_be(:player) { create(:player) }
      let_it_be(:game_c1) { create(:game, competition: child1, game_number: 1, result: "peace_victory") }
      let_it_be(:game_c2) { create(:game, competition: child2, game_number: 1, result: "peace_victory") }

      before do
        create(:game_participation, player: player, game: game_c1, plus: 3, minus: 0, role: peace)
        create(:game_participation, player: player, game: game_c2, plus: 2, minus: 1, role: mafia)
      end

      it 'aggregates stats across the entire subtree' do
        result = Player.with_stats_for_competition(parent).find(player.id)

        expect(result.games_count).to eq(2)
        expect(result.wins_count).to eq(1)
        expect(result.total_rating).to eq(4)
      end
    end

    context 'when player has games in a different competition' do
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:other) { create(:competition, :series) }
      let_it_be(:player) { create(:player) }
      let_it_be(:game_in) { create(:game, competition: competition, game_number: 1, result: "peace_victory") }
      let_it_be(:game_out) { create(:game, competition: other, game_number: 1, result: "peace_victory") }

      before do
        create(:game_participation, player: player, game: game_in, plus: 5, minus: 0, role: peace)
        create(:game_participation, player: player, game: game_out, plus: 10, minus: 0, role: peace)
      end

      it 'excludes games from other competitions' do
        result = Player.with_stats_for_competition(competition).find(player.id)

        expect(result.games_count).to eq(1)
        expect(result.total_rating).to eq(5)
      end
    end

    context 'when plus and minus are nil' do
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:player) { create(:player) }
      let_it_be(:game) { create(:game, competition: competition, game_number: 1, result: "peace_victory") }

      before do
        create(:game_participation, player: player, game: game, plus: nil, minus: nil, role: mafia)
      end

      it 'handles nil with COALESCE' do
        result = Player.with_stats_for_competition(competition).find(player.id)

        expect(result.total_rating).to eq(0)
      end
    end

    context 'when best_move is present' do
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:player) { create(:player) }
      let_it_be(:game) { create(:game, competition: competition, game_number: 1, result: "peace_victory") }

      before do
        create(:game_participation, player: player, game: game, plus: 2, minus: 1, best_move: 0.5, role: peace)
      end

      it 'includes best_move in total_rating' do
        result = Player.with_stats_for_competition(competition).find(player.id)

        expect(result.total_rating).to eq(1.5)
      end
    end

    context "when the player never won" do
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:player) { create(:player) }

      before do
        create(:game_participation, player:, role: mafia, game: create(:game, competition:, result: "peace_victory"))
      end

      it "counts zero wins, not none" do
        expect(Player.with_stats_for_competition(competition).find(player.id).wins_count).to eq(0)
      end
    end

    context "when wins come from the game result and the role" do
      let_it_be(:competition) { create(:competition, :series) }
      let_it_be(:player) { create(:player) }
      let_it_be(:sheriff) { create(:role, code: "sheriff") }
      let_it_be(:don) { create(:role, code: "don") }

      before do
        create(:game_participation, player:, role: sheriff, game: create(:game, competition:, result: "peace_victory"))
        create(:game_participation, player:, role: don, game: create(:game, competition:, result: "mafia_victory"))
        create(:game_participation, player:, role: mafia, game: create(:game, competition:, result: "peace_victory"))
        create(:game_participation, player:, role: peace, game: create(:game, competition:, result: "draw"))
        create(:game_participation, player:, role: peace, game: create(:game, competition:, result: "in_progress"))
        create(:game_participation, player:, role: nil, game: create(:game, competition:, result: "peace_victory"))
      end

      it "counts only the games the player's team won" do
        expect(Player.with_stats_for_competition(competition).find(player.id).wins_count).to eq(2)
      end

      it "still counts every game played" do
        expect(Player.with_stats_for_competition(competition).find(player.id).games_count).to eq(6)
      end
    end
  end

  describe "slug" do
    describe "generation" do
      it "generates a slug from Cyrillic name on create" do
        player = create(:player, name: "Алексей")
        expect(player.slug).to eq("aleksey")
      end

      it "generates a slug from Latin name on create" do
        player = create(:player, name: "John Doe")
        expect(player.slug).to eq("john-doe")
      end

      it "appends hex tail on collision" do
        create(:player, name: "Алексей", slug: "aleksey")
        collider = build(:player, name: "Алексей")
        collider.valid?
        expect(collider.slug).to start_with("aleksey-")
        expect(collider.slug.length).to eq("aleksey-".length + 4)
      end

      it "does not change slug when name is updated" do
        player = create(:player, name: "Алексей")
        original_slug = player.slug
        player.update!(name: "Борис")
        expect(player.slug).to eq(original_slug)
      end
    end

    describe "#to_param" do
      it "returns the slug" do
        player = create(:player, name: "Алексей Петров")
        expect(player.to_param).to eq("aleksey-petrov")
      end
    end
  end
end
