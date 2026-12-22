module Music
  # Every 20 minutes (config/recurring.yml): one SyncPlaylistJob per followed playlist of an active source, for users
  # with music sync access only, so turning the toggle off stops every call to the services.
  class SyncPlaylistsJob < ApplicationJob
    queue_as :default

    def perform
      # Spares the per-user grant checks when the feature is off; music_sync_access? still decides per user.
      return unless FeatureToggle.enabled?(User::MUSIC_SYNC_FEATURE)

      playlists = MusicPlaylist.followed.joins(:music_source).merge(MusicSource.active).includes(music_source: :user)
      ActiveJob.perform_all_later(playlists.select { it.music_source.user.music_sync_access? }.map { SyncPlaylistJob.new(it) })
    end
  end
end
