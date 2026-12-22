require "rails_helper"

RSpec.describe Music::SyncPlaylistsJob do
  include ActiveJob::TestHelper

  subject(:perform) { described_class.perform_now }

  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:source) { create(:music_source, user: judge) }
  let_it_be(:playlist) { create(:music_playlist, music_source: source) }
  let_it_be(:unfollowed) { create(:music_playlist, :unfollowed, music_source: source) }
  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }

  it "enqueues a sync of each followed playlist of an active source" do
    expect { perform }.to have_enqueued_job(Music::SyncPlaylistJob).with(playlist).exactly(:once)
  end

  it "enqueues nothing else" do
    expect { perform }.to have_enqueued_job.exactly(:once)
  end

  context "with an admin's playlist" do
    let_it_be(:admin_playlist) { create(:music_playlist, music_source: create(:music_source, user: create(:user, :admin))) }

    it "syncs it too" do
      expect { perform }.to have_enqueued_job(Music::SyncPlaylistJob).with(admin_playlist)
    end
  end

  context "when the source needs a reconnect" do
    before { source.update!(state: :needs_reconnect) }

    it "skips its playlist" do
      expect { perform }.not_to have_enqueued_job(Music::SyncPlaylistJob)
    end
  end

  context "when the user has no judge grant" do
    let_it_be(:other_playlist) { create(:music_playlist, music_source: create(:music_source)) }

    it "skips their playlist" do
      expect { perform }.not_to have_enqueued_job(Music::SyncPlaylistJob).with(other_playlist)
    end
  end

  context "when the music_sync toggle is off" do
    before do
      toggle.update!(enabled: false)
      allow(MusicPlaylist).to receive(:followed).and_call_original
    end

    it "syncs nothing" do
      expect { perform }.not_to have_enqueued_job(Music::SyncPlaylistJob)
    end

    it "does not look at the playlists" do
      perform
      expect(MusicPlaylist).not_to have_received(:followed)
    end
  end
end
