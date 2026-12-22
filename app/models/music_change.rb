# One entry of the append-only change log of a user's followed playlists: a track `added` or `gone`, seen by the diff
# (`playlist`) or done by a removal (`removal`). Its id is the clients' cursor.
class MusicChange < ApplicationRecord
  belongs_to :user
  belongs_to :music_playlist
  belongs_to :music_track

  enum :kind, { added: "added", gone: "gone" }, prefix: true, validate: true
  enum :cause, { playlist: "playlist", removal: "removal" }, prefix: true, validate: true
end
