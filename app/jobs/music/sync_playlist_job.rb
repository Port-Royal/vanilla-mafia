module Music
  # Diffs one followed playlist with its service. The MusicPlaylist group is shared with the removal job (gh-1442):
  # Solid Queue's semaphore is per group and key, so a removal never commits in the middle of a diff of its playlist.
  class SyncPlaylistJob < ApplicationJob
    queue_as :default

    limits_concurrency to: 1, group: "MusicPlaylist", key: ->(playlist) { playlist }

    # A disconnect deletes the playlist while the job waits.
    discard_on ActiveJob::DeserializationError

    def perform(playlist)
      source = playlist.music_source
      return unless playlist.unfollowed_at.nil? && source.active? && source.user.music_sync_access?

      PlaylistDiffService.call(playlist)
    end
  end
end
