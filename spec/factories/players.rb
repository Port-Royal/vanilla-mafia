FactoryBot.define do
  factory :player do
    sequence(:name) { |n| "Player #{n}" }

    trait :with_photo do
      after(:build) do |player|
        player.photo.attach(io: Rails.root.join("spec/fixtures/files/selfie.jpg").open,
                            filename: "selfie.jpg", content_type: "image/jpeg")
      end
    end
  end
end
