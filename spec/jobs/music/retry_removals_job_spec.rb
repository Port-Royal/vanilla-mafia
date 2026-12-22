require "rails_helper"

RSpec.describe Music::RetryRemovalsJob do
  include ActiveJob::TestHelper

  subject(:perform) { described_class.perform_now }

  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:track) { create(:music_track, music_playlist: create(:music_playlist, music_source: create(:music_source, user: judge))) }
  let_it_be(:due) { create(:music_removal, user: judge, music_track: track, next_attempt_at: 1.minute.ago) }
  let_it_be(:later) { create(:music_removal, user: judge, music_track: track, next_attempt_at: 1.minute.from_now) }
  let_it_be(:waiting) { create(:music_removal, user: judge, music_track: track, next_attempt_at: nil) }
  let_it_be(:done) { create(:music_removal, user: judge, music_track: track, status: "done", next_attempt_at: 1.minute.ago) }
  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }

  it "enqueues the removal of each due removal" do
    expect { perform }.to have_enqueued_job(Music::RemoveTrackJob).with(due).exactly(:once)
  end

  it "enqueues nothing else" do
    expect { perform }.to have_enqueued_job.exactly(:once)
  end

  context "with a due removal of a user without the judge grant" do
    let_it_be(:other) { create(:music_removal, next_attempt_at: 1.minute.ago) }

    it "skips it" do
      expect { perform }.not_to have_enqueued_job(Music::RemoveTrackJob).with(other)
    end
  end

  context "when the music_sync toggle is off" do
    before { toggle.update!(enabled: false) }

    it "enqueues nothing" do
      expect { perform }.not_to have_enqueued_job(Music::RemoveTrackJob)
    end
  end
end
