FactoryBot.define do
  factory :player do
    sequence(:name) { |n| "Player #{n}" }

    trait :with_photo do
      after(:build) do |player|
        # Uploaded inside the block so the file is closed before the player is saved.
        blob = File.open(Rails.root.join("spec/fixtures/files/selfie.jpg"), "rb") do |file|
          ActiveStorage::Blob.create_and_upload!(io: file, filename: "selfie.jpg", content_type: "image/jpeg")
        end
        player.photo.attach(blob)
      end
    end
  end
end
