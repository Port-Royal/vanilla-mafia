require "rails_helper"

RSpec.describe MusicChange do
  describe "associations" do
    subject { build(:music_change) }

    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:music_playlist) }
    it { is_expected.to belong_to(:music_track) }
  end

  describe "validations" do
    subject { build(:music_change) }

    it { is_expected.to define_enum_for(:kind).with_values(added: "added", gone: "gone").backed_by_column_of_type(:string).validating.with_prefix }
    it { is_expected.to define_enum_for(:cause).with_values(playlist: "playlist", removal: "removal").backed_by_column_of_type(:string).validating.with_prefix }
  end

  describe "deleting its track" do
    let_it_be(:change) { create(:music_change) }

    it "deletes the change at the database level" do
      MusicTrack.where(id: change.music_track_id).delete_all
      expect(described_class.exists?(change.id)).to be(false)
    end
  end
end
