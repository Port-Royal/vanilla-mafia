module Music
  # Every 5 minutes (config/recurring.yml): one RemoveTrackJob per pending removal whose next attempt has come, for
  # users with music sync access only. Retries, quota waits and reconnects all go through next_attempt_at, so a lost
  # job or a restart never strands a removal.
  class RetryRemovalsJob < ApplicationJob
    queue_as :default

    def perform
      removals = MusicRemoval.due.includes(:user, music_track: :music_playlist)
      ActiveJob.perform_all_later(removals.select { it.user.music_sync_access? }.map { RemoveTrackJob.new(it) })
    end
  end
end
