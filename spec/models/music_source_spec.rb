require "rails_helper"

RSpec.describe MusicSource do
  describe "associations" do
    subject { build(:music_source) }

    it { is_expected.to belong_to(:user) }
    it { is_expected.to have_many(:music_playlists).dependent(:delete_all) }
    it { is_expected.to have_one(:followed_playlist).class_name("MusicPlaylist") }
  end

  describe "validations" do
    subject { build(:music_source) }

    it { is_expected.to validate_presence_of(:account_id) }
    it { is_expected.to validate_presence_of(:refresh_token) }
    it { is_expected.to validate_presence_of(:scopes) }
    it { is_expected.to validate_inclusion_of(:service).in_array(%w[youtube]) }
    it { is_expected.to validate_uniqueness_of(:service).scoped_to(:user_id) }

    it do
      expect(subject).to define_enum_for(:state).with_values(active: "active", needs_reconnect: "needs_reconnect")
                                                .backed_by_column_of_type(:string).validating
    end
  end

  describe "encryption" do
    let_it_be(:source) { create(:music_source, access_token: "ya29.secret-access", refresh_token: "1//secret-refresh") }
    let(:stored) { described_class.connection.select_one("SELECT access_token, refresh_token FROM music_sources WHERE id = #{source.id}") }

    it "does not store the access token as is" do
      expect(stored["access_token"]).not_to include("ya29.secret-access")
    end

    it "does not store the refresh token as is" do
      expect(stored["refresh_token"]).not_to include("1//secret-refresh")
    end

    it "reads the tokens back" do
      expect(source.reload).to have_attributes(access_token: "ya29.secret-access", refresh_token: "1//secret-refresh")
    end

    context "with a second source of the same token" do
      let(:other) { create(:music_source, access_token: "ya29.secret-access") }
      let(:stored_other) { described_class.connection.select_value("SELECT access_token FROM music_sources WHERE id = #{other.id}") }

      it "encrypts non-deterministically" do
        expect(stored_other).not_to eq(stored["access_token"])
      end
    end

    it "filters the tokens out of inspect" do
      expect(source.inspect).not_to include("secret")
    end

    it "lists the tokens in its filtered attributes" do
      expect(described_class.filter_attributes).to include(:access_token, :refresh_token)
    end
  end

  describe "state_changed_at" do
    let!(:source) { create(:music_source) }

    it "is set on create" do
      expect(source.state_changed_at).to be_within(5.seconds).of(Time.current)
    end

    it "moves when the state changes" do
      travel 1.hour do
        source.update!(state: :needs_reconnect)
        expect(source.state_changed_at).to be_within(5.seconds).of(Time.current)
      end
    end

    it "stays when another column changes" do
      expect { travel(1.hour) { source.update!(account_name: "Другое имя") } }.not_to change(source, :state_changed_at)
    end
  end

  describe "#connector" do
    let(:source) { build(:music_source) }

    it "is the connector of its service, bound to the source" do
      expect(source.connector).to be_a(Music::Connector::Youtube).and(have_attributes(source:))
    end
  end

  describe "#mark_needs_reconnect!" do
    let!(:source) { create(:music_source) }

    before do
      allow(Music::Notifications).to receive(:needs_reconnect)
      source.mark_needs_reconnect!("revoked")
    end

    it "moves the source to needs_reconnect" do
      expect(source.reload).to be_needs_reconnect
    end

    it "stores the error code" do
      expect(source.reload.last_error).to eq("revoked")
    end

    it "tells the user" do
      expect(Music::Notifications).to have_received(:needs_reconnect).with(source).once
    end

    context "when it needed a reconnect already" do
      before { source.mark_needs_reconnect!("unauthorized") }

      it "does not tell the user again" do
        expect(Music::Notifications).to have_received(:needs_reconnect).once
      end

      it "stores the new error code" do
        expect(source.reload.last_error).to eq("unauthorized")
      end
    end
  end

  describe "#follow!" do
    let!(:source) { create(:music_source) }
    let(:ref) { Music::Connector::PlaylistRef.new(external_id: "PLnew", title: "Фон для ночи", item_count: 37) }

    context "when nothing is followed" do
      let!(:playlist) { source.follow!(ref) }

      it "follows a new playlist" do
        expect(source.followed_playlist).to eq(playlist)
      end

      it "stores the external id and title" do
        expect(playlist.reload).to have_attributes(external_id: "PLnew", title: "Фон для ночи", unfollowed_at: nil)
      end

      it "stamps the follow" do
        expect(playlist.followed_at).to be_within(5.seconds).of(Time.current)
      end
    end

    context "when another playlist is followed" do
      let!(:current) { create(:music_playlist, music_source: source, external_id: "PLold") }

      before { source.follow!(ref) }

      it "unfollows it" do
        expect(current.reload.unfollowed_at).to be_within(5.seconds).of(Time.current)
      end

      it "follows the new one" do
        expect(source.reload.followed_playlist.external_id).to eq("PLnew")
      end
    end

    context "when the playlist was followed before" do
      let!(:former) do
        create(:music_playlist, :unfollowed, music_source: source, external_id: "PLnew", title: "Старое имя",
                                             followed_at: 3.days.ago, stale_notified_at: 2.days.ago)
      end

      before { source.follow!(ref) }

      it "resumes the same row" do
        expect(source.reload.followed_playlist).to eq(former)
      end

      it "follows it again" do
        expect(former.reload).to have_attributes(unfollowed_at: nil, title: "Фон для ночи")
      end

      it "stamps the new follow" do
        expect(former.reload.followed_at).to be_within(5.seconds).of(Time.current)
      end

      # The new follow gets its own day before a failing sync is reported again.
      it "forgets the sync-failing notice of the former follow" do
        expect(former.reload.stale_notified_at).to be_nil
      end
    end

    context "when the service gives no title" do
      let(:ref) { Music::Connector::PlaylistRef.new(external_id: "PLnew", title: "", item_count: 0) }

      it "refuses a new playlist" do
        expect { source.follow!(ref) }.to raise_error(ActiveRecord::RecordInvalid)
      end

      context "with another playlist followed" do
        let!(:current) { create(:music_playlist, music_source: source, external_id: "PLold") }

        before { expect { source.follow!(ref) }.to raise_error(ActiveRecord::RecordInvalid) }

        it "keeps following it" do
          expect(current.reload.unfollowed_at).to be_nil
        end
      end

      it "refuses to rename the followed playlist" do
        create(:music_playlist, music_source: source, external_id: "PLnew")
        expect { source.follow!(ref) }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context "when the same playlist is followed already" do
      let!(:current) { create(:music_playlist, music_source: source, external_id: "PLnew", title: "Старое имя", followed_at: 3.days.ago) }

      before { source.follow!(ref) }

      it "keeps following it" do
        expect(current.reload.unfollowed_at).to be_nil
      end

      it "refreshes the title" do
        expect(current.reload.title).to eq("Фон для ночи")
      end

      it "keeps the follow time" do
        expect(current.reload.followed_at).to be_within(1.second).of(3.days.ago)
      end
    end
  end

  describe "#unfollow_playlists!" do
    let!(:source) { create(:music_source) }
    let!(:followed) { create(:music_playlist, music_source: source) }
    let!(:former) { create(:music_playlist, :unfollowed, music_source: source, unfollowed_at: 2.days.ago) }

    before { source.unfollow_playlists! }

    it "unfollows the followed playlist" do
      expect(followed.reload.unfollowed_at).to be_within(5.seconds).of(Time.current)
    end

    it "touches the followed playlist" do
      expect(followed.reload.updated_at).to eq(followed.unfollowed_at)
    end

    it "keeps the time of an earlier unfollow" do
      expect(former.reload.unfollowed_at).to be_within(1.second).of(2.days.ago)
    end
  end

  describe "deletion" do
    let!(:source) { create(:music_source) }
    let!(:playlist) { create(:music_playlist, music_source: source) }

    it "takes its playlists along" do
      expect { source.destroy! }.to change { MusicPlaylist.exists?(playlist.id) }.from(true).to(false)
    end

    it "goes with its user at the database level" do
      expect { source.user.delete }.to change { described_class.exists?(source.id) }.from(true).to(false)
    end
  end
end
