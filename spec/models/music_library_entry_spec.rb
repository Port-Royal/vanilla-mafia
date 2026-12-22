require "rails_helper"

RSpec.describe MusicLibraryEntry do
  describe "associations" do
    subject { build(:music_library_entry) }

    it { is_expected.to belong_to(:music_device) }
  end
end
