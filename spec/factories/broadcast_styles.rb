FactoryBot.define do
  factory :broadcast_style do
    sequence(:name) { |n| "Style #{n}" }

    # Fixture paths under spec/fixtures/files/broadcast, attached under their own file names.
    transient do
      fixtures { [] }
    end

    after(:build) do |style, evaluator|
      evaluator.fixtures.each do |fixture|
        path = Rails.root.join("spec/fixtures/files/broadcast", fixture)
        style.files.attach(io: StringIO.new(path.binread), filename: path.basename.to_s)
      end
    end

    trait :fallback do
      fallback { true }
    end
  end
end
