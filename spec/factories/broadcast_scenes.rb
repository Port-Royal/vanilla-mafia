FactoryBot.define do
  factory :broadcast_scene do
    broadcast_scene_set
    sequence(:name) { |n| "Scene #{n}" }
  end
end
