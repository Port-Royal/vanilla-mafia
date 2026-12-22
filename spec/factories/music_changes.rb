FactoryBot.define do
  factory :music_change do
    music_track
    music_playlist { music_track.music_playlist }
    user { music_playlist.music_source.user }
    kind { "added" }
    cause { "playlist" }
  end
end
