require "rails_helper"

RSpec.describe MusicDevice do
  describe "associations" do
    subject { build(:music_device) }

    it { is_expected.to belong_to(:api_token) }
    it { is_expected.to have_many(:music_library_entries).dependent(:delete_all) }
  end

  describe "deleting its API token" do
    let!(:device) { create(:music_device) }
    let!(:entry) { create(:music_library_entry, music_device: device) }

    it "deletes the device and its library at the database level" do
      ApiToken.where(id: device.api_token_id).delete_all
      expect([ described_class.exists?(device.id), MusicLibraryEntry.exists?(entry.id) ]).to eq([ false, false ])
    end
  end

  describe "a second device of the same token" do
    let_it_be(:device) { create(:music_device) }

    it "is refused by the database" do
      expect { described_class.create!(api_token: device.api_token) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end
end
