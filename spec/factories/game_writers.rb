FactoryBot.define do
  factory :game_writer do
    game
    user
    sequence(:web_id) { |n| "web-writer-#{n}" }
    claimed_at { Time.current }

    trait :api do
      web_id { nil }
      api_token { association :api_token, user: }
    end

    trait :released do
      released_at { Time.current }
    end
  end
end
