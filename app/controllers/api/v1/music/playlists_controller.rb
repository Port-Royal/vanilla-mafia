# The snapshot MafHost starts from: the followed playlists with their present and unavailable tracks, and the cursor
# to read changes from. Both are read in one transaction, so reading changes from the cursor misses nothing and
# repeats nothing.
class Api::V1::Music::PlaylistsController < Api::V1::Music::BaseController
  LISTED_STATES = %w[present unavailable].freeze

  def index
    cursor, playlists, tracks = MusicChange.transaction do
      playlists = followed_playlists.to_a
      [ current_user.music_changes.maximum(:id).to_i, playlists, listed_tracks(playlists) ]
    end
    render json: { cursor: cursor.to_s, playlists: playlists.map { Api::V1::MusicSerializer.playlist(it, tracks.fetch(it.id, [])) } }
  end

  private

  def followed_playlists
    MusicPlaylist.followed.joins(:music_source).where(music_sources: { user_id: current_user.id }).includes(:music_source).order(:id)
  end

  def listed_tracks(playlists)
    MusicTrack.where(music_playlist_id: playlists.map(&:id), state: LISTED_STATES).in_stored_order.group_by(&:music_playlist_id)
  end
end
