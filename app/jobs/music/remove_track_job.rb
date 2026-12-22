module Music
  # Carries out one removal of the app through the connector. It shares the MusicPlaylist group and the playlist key
  # with SyncPlaylistJob: Solid Queue's semaphore is per group and key, so a removal never commits in the middle of a
  # diff of its playlist (the diff would undo it). Stops unless the removal is still due and the user still has
  # access; a skipped removal keeps its next_attempt_at, so RetryRemovalsJob runs it when access returns.
  class RemoveTrackJob < ApplicationJob
    queue_as :default

    limits_concurrency to: 1, group: SyncPlaylistJob::LOCK_GROUP, key: ->(removal) { removal.music_track.music_playlist },
                       duration: SyncPlaylistJob::LOCK_DURATION

    # A disconnect deletes the removal while the job waits.
    discard_on ActiveJob::DeserializationError

    def perform(removal)
      return unless removal.due? && removal.user.music_sync_access?

      RemoveTrackService.call(removal)
    end
  end
end
