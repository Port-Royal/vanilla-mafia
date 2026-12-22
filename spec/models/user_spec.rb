require "rails_helper"

RSpec.describe User, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:player).optional }
    it { is_expected.to have_many(:player_claims).dependent(:destroy) }
    it { is_expected.to have_many(:user_grants).dependent(:destroy) }
    it { is_expected.to have_many(:grants).through(:user_grants) }
    it { is_expected.to have_many(:api_tokens).dependent(:destroy) }
    it { is_expected.to have_many(:music_sources).dependent(:destroy) }
    it { is_expected.to have_many(:music_changes).dependent(:delete_all) }
    it { is_expected.to have_many(:music_removals).dependent(:delete_all) }
    it { is_expected.to have_many(:game_writers).dependent(:delete_all) }
    it { is_expected.to have_many(:game_breakdowns).with_foreign_key(:author_id).inverse_of(:author).dependent(:nullify) }
    it { is_expected.to have_many(:news).with_foreign_key(:author_id).inverse_of(:author).dependent(:nullify) }
    it { is_expected.to have_many(:playback_positions).dependent(:delete_all) }
    it { is_expected.to have_many(:telegram_authors).dependent(:destroy) }
    it { is_expected.to have_many(:reviewed_player_claims).class_name("PlayerClaim").with_foreign_key(:reviewed_by_id).inverse_of(:reviewed_by).dependent(:nullify) }
    it { is_expected.to have_many(:disputed_player_claims).class_name("PlayerClaim").with_foreign_key(:disputed_user_id).inverse_of(:disputed_user).dependent(:nullify) }
    it { is_expected.to have_many(:announcement_dismissals).dependent(:destroy) }
    it { is_expected.to have_one(:podcast_feed_token).dependent(:destroy) }

    # A new table with a foreign key to users must come with an association here, or destroying a user fails on it.
    describe "foreign keys to users" do
      let(:foreign_keys) do
        connection = described_class.connection
        connection.tables.flat_map { |table| connection.foreign_keys(table) }.select { |fk| fk.to_table == "users" }
      end
      let(:handled) do
        described_class.reflect_on_all_associations.select { |reflection| reflection.options[:dependent] && !reflection.through_reflection? }
                       .map { |reflection| [ reflection.klass.table_name, reflection.foreign_key.to_s ] }
      end

      it "finds the foreign keys" do
        expect(foreign_keys).not_to be_empty
      end

      it "has an association with a dependent strategy for each of them" do
        expect(foreign_keys.map { |fk| [ fk.from_table, fk.column ] } - handled).to be_empty
      end
    end
  end

  # Every table with a foreign key to users must be handled here, or destroying the user (account cancellation,
  # Avo) fails on the constraint.
  describe "#destroy" do
    let(:user) { create(:user) }

    context "when the user authored news" do
      let!(:article) { create(:news, author: user) }

      it "keeps the article without an author" do
        user.destroy!

        expect(article.reload.author_id).to be_nil
      end
    end

    context "when the user authored a game breakdown" do
      let!(:breakdown) { create(:game_breakdown, author: user) }

      it "keeps the breakdown without an author" do
        user.destroy!

        expect(breakdown.reload.author_id).to be_nil
      end
    end

    context "when the user has a playback position" do
      let!(:position) { create(:playback_position, user: user) }

      it "deletes the position" do
        user.destroy!

        expect(PlaybackPosition.exists?(position.id)).to be false
      end
    end

    context "when the user is linked to a Telegram author" do
      let(:telegram_author) { create(:telegram_author, user: user, player: create(:player)) }
      let(:payload) do
        { "update_id" => 1,
          "message" => { "text" => "A" * 500, "from" => { "id" => telegram_author.telegram_user_id },
                         "chat" => { "id" => -100_123 }, "date" => 1_710_000_000 } }
      end

      before { telegram_author }

      it "removes the Telegram author from the allow-list" do
        user.destroy!

        expect(TelegramAuthor.exists?(telegram_author.id)).to be false
      end

      it "stops importing their messages without creating a stub user" do
        user.destroy!

        expect { ProcessTelegramWebhookJob.new.perform(payload) }.not_to change { [ News.count, User.count ] }
      end
    end

    context "when the user reviewed a player claim" do
      let!(:claim) { create(:player_claim, status: "approved", reviewed_by: user, reviewed_at: Time.current) }

      it "keeps the claim without a reviewer" do
        user.destroy!

        expect(claim.reload).to have_attributes(reviewed_by_id: nil, status: "approved")
      end
    end

    context "when the user has every kind of dependent row" do
      let(:api_token) { create(:api_token, user: user) }

      before do
        create(:news, author: user)
        create(:game_breakdown, author: user)
        create(:playback_position, user: user)
        create(:telegram_author, user: user)
        create(:player_claim, user: user)
        create(:player_claim, reviewed_by: user)
        create(:user_grant, user: user, grant: Grant.find_or_create_by!(code: "editor"))
        create(:announcement_dismissal, user: user)
        create(:podcast_feed_token, user: user)
        create(:game_writer, :api, user: user, api_token: api_token)
        create(:game_host_state, api_token: api_token)
      end

      it "destroys the user" do
        user.destroy!

        expect(User.exists?(user.id)).to be false
      end
    end
  end

  describe "devise modules" do
    it "includes omniauthable" do
      expect(User.devise_modules).to include(:omniauthable)
    end

    it "configures google_oauth2 as omniauth provider" do
      expect(User.omniauth_providers).to include(:google_oauth2)
    end

    it "includes lockable" do
      expect(User.devise_modules).to include(:lockable)
    end

    it "includes timeoutable" do
      expect(User.devise_modules).to include(:timeoutable)
    end

    it "configures timeout_in to 2 weeks" do
      expect(Devise.timeout_in).to eq(2.weeks)
    end
  end

  describe "database columns" do
    it { is_expected.to have_db_column(:provider).of_type(:string) }
    it { is_expected.to have_db_column(:uid).of_type(:string) }
    it { is_expected.to have_db_index(%i[provider uid]).unique }
    it { is_expected.to have_db_column(:failed_attempts).of_type(:integer).with_options(default: 0, null: false) }
    it { is_expected.to have_db_column(:unlock_token).of_type(:string) }
    it { is_expected.to have_db_column(:locked_at).of_type(:datetime) }
    it { is_expected.to have_db_index(:unlock_token).unique }
  end

  describe "lockable behavior" do
    let(:user) { create(:user) }

    it "locks the account after 5 failed attempts" do
      5.times { user.valid_for_authentication? { false } }
      expect(user.reload.access_locked?).to be true
    end

    it "does not lock after 4 failed attempts" do
      4.times { user.valid_for_authentication? { false } }
      expect(user.reload.access_locked?).to be false
    end

    it "auto-unlocks after the configured unlock_in window has passed" do
      5.times { user.valid_for_authentication? { false } }
      user.update!(locked_at: 16.minutes.ago)
      expect(user.access_locked?).to be false
    end

    it "stays locked while still inside the unlock_in window" do
      5.times { user.valid_for_authentication? { false } }
      user.update!(locked_at: 14.minutes.ago)
      expect(user.access_locked?).to be true
    end

    it "generates an unlock token when locking via :both unlock strategy" do
      5.times { user.valid_for_authentication? { false } }
      expect(user.reload.unlock_token).to be_present
    end
  end

  describe "validations" do
    subject { build(:user) }

    it { is_expected.to validate_presence_of(:email) }
    it { is_expected.to validate_uniqueness_of(:email).case_insensitive }
    it { is_expected.to validate_presence_of(:password) }
    it { is_expected.to validate_inclusion_of(:locale).in_array(%w[ru en]) }


    describe "player_id uniqueness" do
      let(:player) { create(:player) }

      it "allows nil player_id" do
        user = build(:user, player_id: nil)
        expect(user).to be_valid
      end

      it "rejects duplicate player_id" do
        create(:user, player: player)
        user = build(:user, player: player)
        expect(user).not_to be_valid
        expect(user.errors.where(:player_id, :taken)).to be_present
      end
    end
  end

  describe "#display_name" do
    context "when user has no claimed player" do
      let(:user) { create(:user) }

      it "returns email" do
        expect(user.display_name).to eq(user.email)
      end
    end

    context "when user has a claimed player" do
      let(:player) { create(:player, name: "TestPlayer") }
      let(:user) { create(:user, player: player) }

      it "returns email with player name" do
        expect(user.display_name).to eq("#{user.email} (TestPlayer)")
      end
    end
  end

  describe "#has_grant?" do
    let(:user) { create(:user) }
    let(:admin_grant) { Grant.find_or_create_by!(code: "admin") }
    let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

    context "when user has the grant" do
      before { create(:user_grant, user: user, grant: admin_grant) }

      it "returns true" do
        expect(user.has_grant?("admin")).to be true
      end
    end

    context "when user does not have the grant" do
      it "returns false" do
        expect(user.has_grant?("admin")).to be false
      end
    end

    context "when user has a different grant" do
      before { create(:user_grant, user: user, grant: judge_grant) }

      it "returns false for unassigned grant" do
        expect(user.has_grant?("admin")).to be false
      end

      it "returns true for assigned grant" do
        expect(user.has_grant?("judge")).to be true
      end
    end
  end

  describe "#admin?" do
    let(:user) { create(:user) }
    let(:admin_grant) { Grant.find_or_create_by!(code: "admin") }

    context "when user has admin grant" do
      before { create(:user_grant, user: user, grant: admin_grant) }

      it "returns true" do
        expect(user.admin?).to be true
      end
    end

    context "when user has no admin grant" do
      it "returns false" do
        expect(user.admin?).to be false
      end
    end

    context "when user has a different grant" do
      let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

      before { create(:user_grant, user: user, grant: judge_grant) }

      it "returns false" do
        expect(user.admin?).to be false
      end
    end
  end

  describe "#judge?" do
    let(:user) { create(:user) }
    let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

    context "when user has judge grant" do
      before { create(:user_grant, user: user, grant: judge_grant) }

      it "returns true" do
        expect(user.judge?).to be true
      end
    end

    context "when user has no judge grant" do
      it "returns false" do
        expect(user.judge?).to be false
      end
    end

    context "when user has a different grant" do
      let(:admin_grant) { Grant.find_or_create_by!(code: "admin") }

      before { create(:user_grant, user: user, grant: admin_grant) }

      it "returns false" do
        expect(user.judge?).to be false
      end
    end
  end

  describe "#editor?" do
    let(:user) { create(:user) }
    let(:editor_grant) { Grant.find_or_create_by!(code: "editor") }

    context "when user has editor grant" do
      before { create(:user_grant, user: user, grant: editor_grant) }

      it "returns true" do
        expect(user.editor?).to be true
      end
    end

    context "when user has no editor grant" do
      it "returns false" do
        expect(user.editor?).to be false
      end
    end
  end

  describe "#subscriber?" do
    let(:user) { create(:user) }
    let(:subscriber_grant) { Grant.find_or_create_by!(code: "subscriber") }

    context "when user has subscriber grant" do
      before { create(:user_grant, user: user, grant: subscriber_grant) }

      it "returns true" do
        expect(user.subscriber?).to be true
      end
    end

    context "when user has no subscriber grant" do
      it "returns false" do
        expect(user.subscriber?).to be false
      end
    end
  end

  describe "#podcast_access?" do
    context "when user has subscriber grant" do
      let(:user) { create(:user, :subscriber) }

      it "returns true" do
        expect(user.podcast_access?).to be true
      end
    end

    context "when user has admin grant" do
      let(:user) { create(:user, :admin) }

      it "returns true" do
        expect(user.podcast_access?).to be true
      end
    end

    context "when user has neither subscriber nor admin grant" do
      let(:user) { create(:user, :judge) }

      it "returns false" do
        expect(user.podcast_access?).to be false
      end
    end
  end

  describe "#can_manage_protocols?" do
    let(:user) { create(:user) }

    context "when user has admin grant" do
      let(:admin_grant) { Grant.find_or_create_by!(code: "admin") }

      before { create(:user_grant, user: user, grant: admin_grant) }

      it "returns true" do
        expect(user.can_manage_protocols?).to be true
      end
    end

    context "when user has judge grant" do
      let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

      before { create(:user_grant, user: user, grant: judge_grant) }

      it "returns true" do
        expect(user.can_manage_protocols?).to be true
      end
    end

    context "when user has no grants" do
      it "returns false" do
        expect(user.can_manage_protocols?).to be false
      end
    end

    context "when user has editor grant" do
      let(:editor_grant) { Grant.find_or_create_by!(code: "editor") }

      before { create(:user_grant, user: user, grant: editor_grant) }

      it "returns false" do
        expect(user.can_manage_protocols?).to be false
      end
    end
  end

  describe "#live_protocol_access?" do
    let_it_be(:judge) { create(:user, :judge) }
    let_it_be(:admin) { create(:user, :admin) }
    let_it_be(:user) { create(:user) }

    context "when the live_protocol toggle is on" do
      before { create(:feature_toggle, key: "live_protocol", enabled: true) }

      it "is true for a judge" do
        expect(judge.live_protocol_access?).to be(true)
      end

      it "is true for an admin" do
        expect(admin.live_protocol_access?).to be(true)
      end

      it "is false for a user without a protocol grant" do
        expect(user.live_protocol_access?).to be(false)
      end
    end

    context "when the live_protocol toggle is off" do
      before { create(:feature_toggle, key: "live_protocol", enabled: false) }

      it "is false for a judge" do
        expect(judge.live_protocol_access?).to be(false)
      end
    end

    context "when another toggle is on" do
      before { create(:feature_toggle, key: "game_breakdown", enabled: true) }

      it "is false for a judge" do
        expect(judge.live_protocol_access?).to be(false)
      end
    end
  end

  describe "#music_sync_access?" do
    let_it_be(:judge) { create(:user, :judge) }
    let_it_be(:admin) { create(:user, :admin) }
    let_it_be(:user) { create(:user) }

    context "when the music_sync toggle is on" do
      before { create(:feature_toggle, key: "music_sync", enabled: true) }

      it "is true for a judge" do
        expect(judge.music_sync_access?).to be(true)
      end

      it "is true for an admin" do
        expect(admin.music_sync_access?).to be(true)
      end

      it "is false for a user without a protocol grant" do
        expect(user.music_sync_access?).to be(false)
      end
    end

    context "when the music_sync toggle is off" do
      before { create(:feature_toggle, key: "music_sync", enabled: false) }

      it "is false for a judge" do
        expect(judge.music_sync_access?).to be(false)
      end
    end

    context "when only the live_protocol toggle is on" do
      before { create(:feature_toggle, key: "live_protocol", enabled: true) }

      it "is false for a judge" do
        expect(judge.music_sync_access?).to be(false)
      end
    end
  end

  describe "#api_token_access?" do
    let_it_be(:judge) { create(:user, :judge) }
    let_it_be(:user) { create(:user) }

    context "when only the live_protocol toggle is on" do
      before { create(:feature_toggle, key: "live_protocol", enabled: true) }

      it "is true for a judge" do
        expect(judge.api_token_access?).to be(true)
      end
    end

    context "when only the music_sync toggle is on" do
      before { create(:feature_toggle, key: "music_sync", enabled: true) }

      it "is true for a judge" do
        expect(judge.api_token_access?).to be(true)
      end

      it "is false for a user without a protocol grant" do
        expect(user.api_token_access?).to be(false)
      end
    end

    context "when both toggles are off" do
      it "is false for a judge" do
        expect(judge.api_token_access?).to be(false)
      end
    end
  end

  describe "API tokens when the claimed player is unlinked" do
    let!(:user) { create(:user, :judge, player: create(:player)) }
    let!(:active) { create(:api_token, user:) }
    let!(:revoked) { create(:api_token, user:, revoked_at: Time.zone.local(2026, 1, 1)) }
    let!(:foreign) { create(:api_token) }

    context "when the player is unlinked" do
      before { user.update!(player: nil) }

      it "revokes the active tokens of the user" do
        expect(active.reload.revoked_at).to be_within(5.seconds).of(Time.current)
      end

      it "records the change on the token" do
        expect(active.reload.updated_at).to eq(active.reload.revoked_at)
      end

      it "keeps the first revocation time of a revoked token" do
        expect(revoked.reload.revoked_at).to eq(Time.zone.local(2026, 1, 1))
      end

      it "keeps the tokens of other users active" do
        expect(foreign.reload.revoked_at).to be_nil
      end
    end

    context "when the user is linked to another player" do
      before { user.update!(player: create(:player)) }

      it "keeps the tokens active" do
        expect(active.reload.revoked_at).to be_nil
      end
    end

    context "when another attribute changes" do
      before { user.update!(locale: "en") }

      it "keeps the tokens active" do
        expect(active.reload.revoked_at).to be_nil
      end
    end

    context "when a user without a player is updated" do
      let!(:user) { create(:user, :judge) }

      before { user.update!(locale: "en") }

      it "keeps the tokens active" do
        expect(active.reload.revoked_at).to be_nil
      end
    end
  end

  describe "#can_manage_news?" do
    let(:user) { create(:user) }

    context "when user has admin grant" do
      let(:admin_grant) { Grant.find_or_create_by!(code: "admin") }

      before { create(:user_grant, user: user, grant: admin_grant) }

      it "returns true" do
        expect(user.can_manage_news?).to be true
      end
    end

    context "when user has editor grant" do
      let(:editor_grant) { Grant.find_or_create_by!(code: "editor") }

      before { create(:user_grant, user: user, grant: editor_grant) }

      it "returns true" do
        expect(user.can_manage_news?).to be true
      end
    end

    context "when user has no grants" do
      it "returns false" do
        expect(user.can_manage_news?).to be false
      end
    end

    context "when user has judge grant" do
      let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

      before { create(:user_grant, user: user, grant: judge_grant) }

      it "returns false" do
        expect(user.can_manage_news?).to be false
      end
    end
  end

  describe "#can_view_help?" do
    let(:user) { create(:user) }

    context "when user has admin grant" do
      let(:admin_grant) { Grant.find_or_create_by!(code: "admin") }

      before { create(:user_grant, user: user, grant: admin_grant) }

      it "returns true" do
        expect(user.can_view_help?).to be true
      end
    end

    context "when user has judge grant" do
      let(:judge_grant) { Grant.find_or_create_by!(code: "judge") }

      before { create(:user_grant, user: user, grant: judge_grant) }

      it "returns true" do
        expect(user.can_view_help?).to be true
      end
    end

    context "when user has no grants" do
      it "returns false" do
        expect(user.can_view_help?).to be false
      end
    end

    context "when user has editor grant" do
      let(:editor_grant) { Grant.find_or_create_by!(code: "editor") }

      before { create(:user_grant, user: user, grant: editor_grant) }

      it "returns false" do
        expect(user.can_view_help?).to be false
      end
    end

    context "when user has subscriber grant" do
      let(:subscriber_grant) { Grant.find_or_create_by!(code: "subscriber") }

      before { create(:user_grant, user: user, grant: subscriber_grant) }

      it "returns false" do
        expect(user.can_view_help?).to be false
      end
    end
  end

  describe "#claimed_player?" do
    context "when user has a claimed player" do
      let(:player) { create(:player) }
      let(:user) { create(:user, player: player) }

      it "returns true" do
        expect(user.claimed_player?).to be true
      end
    end

    context "when user has no claimed player" do
      let(:user) { build(:user) }

      it "returns false" do
        expect(user.claimed_player?).to be false
      end
    end
  end

  describe "#pending_claim?" do
    context "when user has a pending claim" do
      let(:user) { create(:user) }

      before { create(:player_claim, user: user, status: "pending") }

      it "returns true" do
        expect(user.pending_claim?).to be true
      end
    end

    context "when user has no pending claim" do
      let(:user) { create(:user) }

      it "returns false" do
        expect(user.pending_claim?).to be false
      end
    end

    context "when user has only non-pending claims" do
      let(:user) { create(:user) }

      before { create(:player_claim, user: user, status: "rejected") }

      it "returns false" do
        expect(user.pending_claim?).to be false
      end
    end
  end

  describe "#pending_dispute?" do
    let(:player) { create(:player) }
    let!(:owner) { create(:user, player: player) }
    let(:user) { create(:user) }

    context "when user has a pending dispute claim" do
      before { create(:player_claim, :dispute, user: user, player: player) }

      it "returns true" do
        expect(user.pending_dispute?).to be true
      end
    end

    context "when user has no pending dispute" do
      it "returns false" do
        expect(user.pending_dispute?).to be false
      end
    end

    context "when user has only non-pending dispute claims" do
      before { create(:player_claim, :dispute, user: user, player: player, status: "rejected") }

      it "returns false" do
        expect(user.pending_dispute?).to be false
      end
    end

    context "when user has a pending non-dispute claim" do
      let(:other_player) { create(:player) }

      before { create(:player_claim, user: user, player: other_player, status: "pending") }

      it "returns false" do
        expect(user.pending_dispute?).to be false
      end
    end
  end

  describe "#pending_claim_for" do
    let(:user) { create(:user) }
    let(:player) { create(:player) }

    context "when user has a pending claim for the player" do
      let!(:claim) { create(:player_claim, user: user, player: player, status: "pending") }

      it "returns the claim" do
        expect(user.pending_claim_for(player)).to eq(claim)
      end
    end

    context "when user has no pending claim for the player" do
      it "returns nil" do
        expect(user.pending_claim_for(player)).to be_nil
      end
    end

    context "when user has a non-pending claim for the player" do
      before { create(:player_claim, user: user, player: player, status: "approved") }

      it "returns nil" do
        expect(user.pending_claim_for(player)).to be_nil
      end
    end
  end

  describe ".random_password" do
    subject(:password) { described_class.random_password }

    let(:user) { build(:user, password: password, password_confirmation: password) }

    context "when the Devise token has letters only" do
      before { allow(Devise).to receive(:friendly_token).with(32).and_return("abcdefghABCDEFGHabcdefghABCDEFGH") }

      it "starts with the token" do
        expect(password).to start_with("abcdefghABCDEFGHabcdefghABCDEFGH")
      end

      it "adds one character of each class" do
        expect(password.delete_prefix("abcdefghABCDEFGHabcdefghABCDEFGH"))
          .to match(/\A[a-z][A-Z]\d[#{Regexp.escape(described_class::RANDOM_PASSWORD_SYMBOLS)}]\z/o)
      end

      it "passes the password strength rule" do
        expect(user).to be_valid
      end
    end

    context "with the real Devise token" do
      it "is 36 characters long" do
        expect(password.length).to eq(36)
      end

      it "differs between calls" do
        expect(password).not_to eq(described_class.random_password)
      end

      context "when generated many times" do
        let(:users) do
          Array.new(200) do
            generated = described_class.random_password
            build(:user, password: generated, password_confirmation: generated)
          end
        end

        it "always gives a valid user" do
          expect(users).to all(be_valid)
        end
      end
    end
  end

  describe ".find_or_create_telegram_stub!" do
    let(:player) { create(:player) }

    context "when no stub exists for the player" do
      it "creates a new user record" do
        expect { described_class.find_or_create_telegram_stub!(player) }.to change(described_class, :count).by(1)
      end

      it "links the stub to the player" do
        expect(described_class.find_or_create_telegram_stub!(player).player).to eq(player)
      end

      it "marks stub_source as telegram" do
        expect(described_class.find_or_create_telegram_stub!(player).stub_source).to eq("telegram")
      end

      it "locks access immediately" do
        expect(described_class.find_or_create_telegram_stub!(player)).to be_access_locked
      end

      it "uses a deterministic stub email" do
        expect(described_class.find_or_create_telegram_stub!(player).email).to eq("telegram-#{player.id}@stub.invalid")
      end
    end

    context "when a stub already exists for the player" do
      let!(:existing) { described_class.find_or_create_telegram_stub!(player) }

      it "returns the existing stub" do
        expect(described_class.find_or_create_telegram_stub!(player)).to eq(existing)
      end

      it "does not create another record" do
        expect { described_class.find_or_create_telegram_stub!(player) }.not_to change(described_class, :count)
      end

      it "skips the create path entirely" do
        expect(described_class).not_to receive(:create_telegram_stub!)
        described_class.find_or_create_telegram_stub!(player)
      end
    end

    context "when a concurrent process inserts the stub between find and create (race)" do
      it "rescues RecordNotUnique and returns the racing stub" do
        racing_stub = nil
        allow(described_class).to receive(:create_telegram_stub!) do |p|
          racing_stub = described_class.new(
            player: p,
            stub_source: "telegram",
            email: "telegram-#{p.id}@stub.invalid",
            password: SecureRandom.hex(32)
          )
          racing_stub.save!(validate: false)
          raise ActiveRecord::RecordNotUnique, "users.player_id"
        end

        result = described_class.find_or_create_telegram_stub!(player)
        expect(result).to eq(racing_stub)
      end
    end

    it "does not send Devise unlock instructions when creating a stub" do
      expect_any_instance_of(described_class).not_to receive(:send_unlock_instructions)
      described_class.find_or_create_telegram_stub!(player)
    end
  end

  describe "#telegram_stub?" do
    it "returns true when stub_source is 'telegram'" do
      expect(build(:user, stub_source: "telegram").telegram_stub?).to be true
    end

    it "returns false when stub_source is nil" do
      expect(build(:user, stub_source: nil).telegram_stub?).to be false
    end

    it "returns false when stub_source is some other string" do
      expect(build(:user, stub_source: "other").telegram_stub?).to be false
    end
  end

  describe "#active_for_authentication?" do
    let(:player) { create(:player) }

    it "returns true for a regular unlocked user" do
      expect(create(:user)).to be_active_for_authentication
    end

    it "returns false for a locked telegram stub" do
      stub = described_class.find_or_create_telegram_stub!(player)
      expect(stub).not_to be_active_for_authentication
    end

    it "returns false for an unlocked telegram stub" do
      stub = described_class.find_or_create_telegram_stub!(player)
      stub.unlock_access!
      expect(stub).not_to be_active_for_authentication
    end

    it "returns false for a locked regular user" do
      user = create(:user)
      user.lock_access!
      expect(user).not_to be_active_for_authentication
    end
  end
end
