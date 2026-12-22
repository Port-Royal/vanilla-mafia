FactoryBot.define do
  factory :music_removal do
    music_track
    user { music_track.music_playlist.music_source.user }
    sequence(:client_id) { |n| "client-#{n}" }
    next_attempt_at { Time.current }
  end
end
