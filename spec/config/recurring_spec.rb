require "rails_helper"
require "fugit"

RSpec.describe "config/recurring.yml" do # rubocop:disable RSpec/DescribeClass
  let(:production) { ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/recurring.yml")).fetch("production") }

  describe "music playlist sync" do
    let(:task) { production.fetch("music_sync_playlists") }

    it "runs Music::SyncPlaylistsJob" do
      expect(task.fetch("class").constantize).to eq(Music::SyncPlaylistsJob)
    end

    it "runs every 20 minutes" do
      expect(Fugit.parse(task.fetch("schedule")).rough_frequency).to eq(20.minutes.to_i)
    end
  end
end
