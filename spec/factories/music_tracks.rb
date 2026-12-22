FactoryBot.define do
  factory :music_track do
    music_playlist
    sequence(:external_id) { |n| format("video%06d", n) }
    key { "youtube:#{external_id}" }
    item_ids { [ "item-#{external_id}" ] }
    artist { "Rick Astley" }
    title { "Never Gonna Give You Up" }
    duration_ms { 213_000 }
    state { "present" }
    first_seen_at { Time.current }

    trait :unavailable do
      state { "unavailable" }
    end

    trait :gone do
      state { "gone" }
      item_ids { [] }
    end
  end
end
