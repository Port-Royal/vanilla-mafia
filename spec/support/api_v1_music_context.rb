# Setup shared by the /api/v1/music request specs: a judge with a token and both API toggles on, so the access
# examples prove the music endpoints answer to music_sync, not to live_protocol.
RSpec.shared_context "with the music API" do
  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user: judge) }

  let!(:toggles) { %w[music_sync live_protocol].map { create(:feature_toggle, key: it, enabled: true) } }
  let(:headers) { { "Authorization" => "Bearer #{api_token.value}" } }
  let(:json) { response.parsed_body }

  def error_body(code, message, details = {})
    { "error" => { "code" => code, "message" => message, "details" => details.deep_stringify_keys } }
  end

  def track_json(track)
    { "key" => track.key, "service" => "youtube", "external_id" => track.external_id, "artist" => track.artist,
      "title" => track.title, "duration_ms" => track.duration_ms, "isrc" => track.isrc,
      "url" => "https://music.youtube.com/watch?v=#{track.external_id}", "state" => track.state }
  end
end
