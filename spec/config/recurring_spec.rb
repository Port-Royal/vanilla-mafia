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

  describe "music removal retries" do
    let(:task) { production.fetch("music_retry_removals") }

    it "runs Music::RetryRemovalsJob" do
      expect(task.fetch("class").constantize).to eq(Music::RetryRemovalsJob)
    end

    it "runs every 5 minutes" do
      expect(Fugit.parse(task.fetch("schedule")).rough_frequency).to eq(5.minutes.to_i)
    end
  end

  describe "music missing tracks reminder" do
    let(:task) { production.fetch("music_remind_missing") }

    it "runs Music::RemindMissingJob" do
      expect(task.fetch("class").constantize).to eq(Music::RemindMissingJob)
    end

    it "runs every day at noon" do
      expect(Fugit.parse(task.fetch("schedule")).to_cron_s).to eq("0 12 * * *")
    end
  end
end
