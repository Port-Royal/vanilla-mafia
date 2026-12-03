FactoryBot.define do
  factory :game_host_state do
    game
    api_token
    phase { "day" }
    sent_at { Time.current }
    received_at { Time.current }
  end
end
