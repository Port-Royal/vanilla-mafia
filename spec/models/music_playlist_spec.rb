require "rails_helper"

RSpec.describe MusicPlaylist do
  describe "associations" do
    it { is_expected.to belong_to(:music_source) }
    it { is_expected.to have_many(:music_tracks).dependent(:delete_all) }
    it { is_expected.to have_many(:music_changes).dependent(:delete_all) }
  end

  describe "validations" do
    subject { build(:music_playlist) }

    it { is_expected.to validate_presence_of(:external_id) }
    it { is_expected.to validate_presence_of(:title) }
    it { is_expected.to validate_presence_of(:followed_at) }
    it { is_expected.to validate_uniqueness_of(:external_id).scoped_to(:music_source_id) }

    it do
      expect(subject).to define_enum_for(:state).with_values(ok: "ok", missing: "missing")
                                                .backed_by_column_of_type(:string).validating
    end
  end

  describe ".followed" do
    let_it_be(:followed) { create(:music_playlist) }
    let_it_be(:unfollowed) { create(:music_playlist, :unfollowed) }

    it "lists only the playlists without an unfollow" do
      expect(described_class.followed).to contain_exactly(followed)
    end
  end

  describe "one followed playlist per source" do
    let_it_be(:source) { create(:music_source) }
    let_it_be(:followed) { create(:music_playlist, music_source: source) }

    it "refuses a second followed playlist at the database level" do
      expect { build(:music_playlist, music_source: source).save(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "allows unfollowed playlists next to the followed one" do
      expect(create(:music_playlist, :unfollowed, music_source: source)).to be_persisted
    end
  end
end
