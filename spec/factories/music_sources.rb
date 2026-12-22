FactoryBot.define do
  factory :music_source do
    user
    service { "youtube" }
    sequence(:account_id) { |n| format("UC%022d", n) }
    account_name { "Ведущий Иван" }
    access_token { "ya29.access-token" }
    refresh_token { "1//refresh-token" }
    access_token_expires_at { 1.hour.from_now }
    scopes { "https://www.googleapis.com/auth/youtube" }

    trait :needs_reconnect do
      state { "needs_reconnect" }
      last_error { "revoked" }
    end
  end
end
