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

  describe ".last_issued_id" do
    context "when no change was ever recorded" do
      it "is 0" do
        expect(described_class.last_issued_id).to eq(0)
      end
    end

    context "when SQLite holds no counter for the table yet" do
      before { described_class.connection.execute("DELETE FROM sqlite_sequence WHERE name = 'music_changes'") }

      it "is 0" do
        expect(described_class.last_issued_id).to eq(0)
      end
    end

    context "when the newest changes were deleted" do
      let!(:kept) { create(:music_change) }
      let!(:deleted) { create(:music_change) }

      before { described_class.where(id: deleted.id).delete_all }

      it "is still the highest id ever issued" do
        expect(described_class.last_issued_id).to eq(deleted.id)
      end

      it "is above the highest id left" do
        expect(described_class.last_issued_id).to be > kept.id
      end
    end
  end

  describe "deleting its track" do
    let_it_be(:change) { create(:music_change) }

    it "deletes the change at the database level" do
      MusicTrack.where(id: change.music_track_id).delete_all
      expect(described_class.exists?(change.id)).to be(false)
    end
  end
end
