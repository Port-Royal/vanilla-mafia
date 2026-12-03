FactoryBot.define do
  factory :game_protocol_tombstone do
    game
    sequence(:client_id) { |n| "tombstone-#{n}" }
    sequence(:action_id) { |n| "tombstone-action-#{n}" }
    deleted_at { Time.current }
  end
end
