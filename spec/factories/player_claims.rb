FactoryBot.define do
  factory :player_claim do
    user
    player
    status { "pending" }

    trait :dispute do
      dispute { true }
      evidence { "This is my profile." }
      disputed_user { player.user }
    end
  end
end
