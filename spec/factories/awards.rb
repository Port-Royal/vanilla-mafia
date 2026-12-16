FactoryBot.define do
  factory :award do
    sequence(:title) { |n| "Award #{n}" }
    staff { false }

    trait :with_icon do
      after(:build) do |award|
        # Uploaded inside the block so the file is closed before the award is saved.
        blob = File.open(Rails.root.join("spec/fixtures/files/selfie.jpg"), "rb") do |file|
          ActiveStorage::Blob.create_and_upload!(io: file, filename: "award_icon.jpg", content_type: "image/jpeg")
        end
        award.icon.attach(blob)
      end
    end
  end
end
