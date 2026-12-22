module Music
  # Diffs one followed playlist with its service and tells the user when the run recorded changes. The MusicPlaylist group is shared with the removal job (gh-1442):
  # Solid Queue's semaphore is per group and key, so a removal never commits in the middle of a diff of its playlist.
  class SyncPlaylistJob < ApplicationJob
    LOCK_GROUP = "MusicPlaylist".freeze
    # The semaphore expires after this, so it must outlast the longest run of the sync and of the removal job: a
    # 600-track read is about 25 requests of at most 20 s each (Music::Http timeouts). Below the 20-minute schedule.
    LOCK_DURATION = 15.minutes

    queue_as :default

    limits_concurrency to: 1, group: LOCK_GROUP, key: ->(playlist) { playlist }, duration: LOCK_DURATION

    # A disconnect deletes the playlist while the job waits.
    discard_on ActiveJob::DeserializationError

    def perform(playlist)
      source = playlist.music_source
      return unless playlist.unfollowed_at.nil? && source.active? && source.user.music_sync_access?

      changes = PlaylistDiffService.call(playlist)
      Notifications.changes(playlist, changes) if changes.any?
    end
  end
end
