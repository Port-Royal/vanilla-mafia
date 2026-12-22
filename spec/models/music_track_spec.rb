require "rails_helper"

RSpec.describe MusicTrack do
  describe "associations" do
    subject { build(:music_track) }

    it { is_expected.to belong_to(:music_playlist) }
    it { is_expected.to have_many(:music_changes).dependent(:delete_all) }
    it { is_expected.to have_many(:music_removals).dependent(:delete_all) }
  end

  describe "validations" do
    subject { build(:music_track) }

    it { is_expected.to validate_presence_of(:external_id) }
    it { is_expected.to validate_length_of(:external_id).is_at_most(64) }
    it { is_expected.to validate_presence_of(:artist) }
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_presence_of(:first_seen_at) }
    it { is_expected.to validate_uniqueness_of(:key).scoped_to(:music_playlist_id) }

    it do
      expect(subject).to define_enum_for(:state).with_values(present: "present", unavailable: "unavailable", gone: "gone")
                                                .backed_by_column_of_type(:string).validating.with_prefix
    end

    it { is_expected.to allow_values("youtube:dQw4w9WgXcQ", "spotify:4uLU6hMCjMI75M1A2tKUQC", "yt:a", "ab:#{'x' * 64}").for(:key) }

    it do
      expect(subject).not_to allow_values(nil, "", "youtube", "youtube:", ":abc", "Youtube:abc", "1tube:abc", "y:abc",
                                          "#{'a' * 17}:abc", "youtube:#{'x' * 65}", "youtube:a b", "youtube:abc\n",
                                          "youtube:abc:def").for(:key)
    end

    it { is_expected.to allow_values(nil, "USRC17607839", "GBAYE0601498").for(:isrc) }
    it { is_expected.not_to allow_values("", "USRC1760783", "USRC176078390", "1SRC17607839", "USRC1760783X", "usrc17607839x").for(:isrc) }
  end

  describe "#isrc" do
    it "is stored upper case without hyphens" do
      expect(build(:music_track, isrc: "us-rc1-76-07839").isrc).to eq("USRC17607839")
    end
  end

  describe "#state_changed_at" do
    let(:track) { create(:music_track) }

    it "is stamped on create" do
      freeze_time { expect(track.state_changed_at).to eq(Time.current) }
    end

    context "when the state changes" do
      before { track.update!(state_changed_at: 1.day.ago) }

      it "is stamped again" do
        freeze_time do
          track.update!(state: :gone)
          expect(track.state_changed_at).to eq(Time.current)
        end
      end
    end

    context "when only metadata changes" do
      before { track.update!(state_changed_at: 1.day.ago.round) }

      it "is kept" do
        expect { track.update!(title: "Other") }.not_to change(track, :state_changed_at)
      end
    end
  end

  describe ".in_stored_order" do
    let_it_be(:playlist) { create(:music_playlist) }
    let_it_be(:later) { create(:music_track, music_playlist: playlist, first_seen_at: 1.hour.ago) }
    let_it_be(:earlier_first) { create(:music_track, music_playlist: playlist, first_seen_at: 2.hours.ago) }
    let_it_be(:earlier_second) { create(:music_track, music_playlist: playlist, first_seen_at: earlier_first.first_seen_at) }

    it "orders by first_seen_at, then id" do
      expect(playlist.music_tracks.in_stored_order).to eq([ earlier_first, earlier_second, later ])
    end
  end

  describe "#service" do
    it "is the prefix of the key" do
      expect(build(:music_track, key: "spotify:4uLU6hMCjMI75M1A2tKUQC").service).to eq("spotify")
    end
  end

  describe "#url" do
    it "is the public page of the track at its service" do
      expect(build(:music_track, key: "youtube:dQw4w9WgXcQ", external_id: "dQw4w9WgXcQ").url).to eq("https://music.youtube.com/watch?v=dQw4w9WgXcQ")
    end
  end

  describe ".followed_by" do
    let_it_be(:user) { create(:user) }
    let_it_be(:playlist) { create(:music_playlist, music_source: create(:music_source, user:)) }
    let_it_be(:track) { create(:music_track, music_playlist: playlist) }
    let_it_be(:unfollowed_track) { create(:music_track, music_playlist: create(:music_playlist, :unfollowed, music_source: playlist.music_source)) }
    let_it_be(:other_track) { create(:music_track) }

    it "lists the tracks of the user's followed playlists" do
      expect(described_class.followed_by(user)).to eq([ track ])
    end
  end
end
