FactoryBot.define do
  factory :broadcast_scene_set do
    sequence(:name) { |n| "Scene set #{n}" }
    theme { "Зимний сезон" }
  end
end
