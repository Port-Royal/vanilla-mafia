FactoryBot.define do
  factory :music_library_entry do
    music_device
    sequence(:key) { |n| format("youtube:video%06d", n) }
  end
end
