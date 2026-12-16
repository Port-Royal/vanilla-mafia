FactoryBot.define do
  factory :competition_video do
    competition
    sequence(:url) { |n| "https://www.youtube.com/watch?v=video#{n}" }
  end
end
