require "rails_helper"

RSpec.describe Music::RemoveTrackJob do
  subject(:perform) { described_class.perform_now(removal) }

  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:source) { create(:music_source, user: judge) }
  let_it_be(:playlist) { create(:music_playlist, music_source: source) }
  let_it_be(:track) { create(:music_track, music_playlist: playlist) }

  let!(:removal) { create(:music_removal, user: judge, music_track: track, next_attempt_at: Time.current) }
  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }

  before { allow(Music::RemoveTrackService).to receive(:call) }

  describe "concurrency" do
    it "runs one job per playlist at a time" do
      expect(described_class.concurrency_limit).to eq(1)
    end

    it "shares the MusicPlaylist group with the sync" do
      expect(described_class.concurrency_group).to eq("MusicPlaylist")
    end

    it "holds the lock as long as the sync does" do
      expect(described_class.concurrency_duration).to eq(Music::SyncPlaylistJob.concurrency_duration)
    end

    it "blocks the sync of the same playlist" do
      expect(described_class.new(removal).concurrency_key).to eq(Music::SyncPlaylistJob.new(playlist).concurrency_key)
    end

    it "does not block the sync of another playlist" do
      expect(described_class.new(removal).concurrency_key).not_to eq(Music::SyncPlaylistJob.new(create(:music_playlist)).concurrency_key)
    end
  end

  it "carries out the removal" do
    perform
    expect(Music::RemoveTrackService).to have_received(:call).with(removal)
  end

  shared_examples "a skipped removal" do
    it "does not carry it out" do
      perform
      expect(Music::RemoveTrackService).not_to have_received(:call)
    end
  end

  context "when the removal is done already" do
    before { removal.finish!("removed") }

    it_behaves_like "a skipped removal"
  end

  context "when the removal failed" do
    before { removal.fail!("forbidden") }

    it_behaves_like "a skipped removal"
  end

  context "when the next attempt has not come yet" do
    before { removal.update!(next_attempt_at: 1.minute.from_now) }

    it_behaves_like "a skipped removal"
  end

  context "when the removal waits for a reconnect" do
    before { removal.update!(next_attempt_at: nil) }

    it_behaves_like "a skipped removal"
  end

  context "when the music_sync toggle is off" do
    before { toggle.update!(enabled: false) }

    it_behaves_like "a skipped removal"

    it "keeps the next attempt" do
      expect { perform }.not_to(change { removal.reload.next_attempt_at })
    end
  end

  context "when the user lost the judge grant" do
    before { judge.user_grants.destroy_all }

    it_behaves_like "a skipped removal"
  end

  context "when the source was disconnected after the job was enqueued" do
    include ActiveJob::TestHelper

    before do
      described_class.perform_later(removal)
      source.destroy!
    end

    it "drops the job" do
      expect { perform_enqueued_jobs }.not_to raise_error
    end
  end
end
