# Music records as the API shows them. Times are ISO 8601 UTC with milliseconds, cursors decimal strings.
# Contract: docs/superpowers/specs/2026-12-21-music-playlist-sync-design.md
module Api::V1::MusicSerializer
  module_function

  def track(track)
    { key: track.key, service: track.service, external_id: track.external_id, artist: track.artist, title: track.title,
      duration_ms: track.duration_ms, isrc: track.isrc, url: track.url, state: track.state }
  end

  # tracks: the playlist's present and unavailable tracks, in stored order.
  def playlist(playlist, tracks)
    source = playlist.music_source
    connector_class = source.connector.class
    { service: source.service, external_id: playlist.external_id, title: playlist.title,
      url: connector_class.playlist_url(playlist.external_id),
      source: { account_name: source.account_name, state: source.state, can_remove: connector_class.capabilities.remove },
      state: playlist.state, last_synced_at: time(playlist.last_synced_at), last_read_error: playlist.last_read_error,
      last_read_failed_at: time(playlist.last_read_failed_at), tracks: tracks.map { track(it) } }
  end

  def change(change)
    playlist = change.music_playlist
    { cursor: change.id.to_s, kind: change.kind, cause: change.cause, at: time(change.created_at),
      playlist: { service: playlist.music_source.service, external_id: playlist.external_id }, track: track(change.music_track) }
  end

  def removal(removal)
    { client_id: removal.client_id, key: removal.music_track.key, status: removal.status, outcome: removal.outcome,
      attempts: removal.attempts, requested_at: time(removal.requested_at), completed_at: time(removal.completed_at) }
  end

  def device(device)
    { push: device.fcm_token.present?, registered_at: time(device.fcm_token_registered_at) }
  end

  def time(value)
    value.utc.iso8601(3) if value
  end
end
