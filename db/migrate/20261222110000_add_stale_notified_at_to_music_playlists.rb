class AddStaleNotifiedAtToMusicPlaylists < ActiveRecord::Migration[8.1]
  # When the user was told that the playlist's sync keeps failing; the next successful read clears it (gh-1443 sends
  # the notice).
  def change
    add_column :music_playlists, :stale_notified_at, :datetime
  end
end
