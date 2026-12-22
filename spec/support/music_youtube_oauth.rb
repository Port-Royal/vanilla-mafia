# `:youtube_oauth` examples run with the YouTube OAuth client configured, as production will be once the Google Cloud
# project exists; the suite itself runs without it.
RSpec.configure do |config|
  config.around(:each, :youtube_oauth) do |example|
    music = Rails.application.config.x.music
    original = [ music.youtube_client_id, music.youtube_client_secret ]
    music.youtube_client_id = "client-1.apps.googleusercontent.com"
    music.youtube_client_secret = "client-secret-1"
    example.run
  ensure
    music.youtube_client_id, music.youtube_client_secret = original
  end
end
