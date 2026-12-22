FactoryBot.define do
  factory :music_playlist do
    music_source
    sequence(:external_id) { |n| "PLplaylist#{n}" }
    title { "Вечер мафии" }
    followed_at { Time.current }

    trait :unfollowed do
      unfollowed_at { Time.current }
    end
  end
end
