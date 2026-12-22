require "rails_helper"

RSpec.describe "API v1: the music library inventory" do
  include_context "with the music API"

  let_it_be(:playlist) { create(:music_playlist, music_source: create(:music_source, user: judge)) }
  let_it_be(:held) { create(:music_track, music_playlist: playlist, key: "youtube:dQw4w9WgXcQ", first_seen_at: 2.hours.ago) }
  let_it_be(:missing) { create(:music_track, music_playlist: playlist, key: "youtube:9bZkp7q19f0", first_seen_at: 1.hour.ago) }
  let_it_be(:unavailable) { create(:music_track, :unavailable, music_playlist: playlist) }

  let(:body) { { keys: [ "youtube:dQw4w9WgXcQ", "youtube:oHg5SJYRHA0", "local:7f3a91" ] } }
  let(:stored_keys) { MusicLibraryEntry.joins(:music_device).where(music_devices: { api_token_id: api_token.id }).pluck(:key) }

  def request!(request_headers)
    put api_v1_music_inventory_path, params: body, headers: request_headers, as: :json
  end

  it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

  context "with a library" do
    before { request!(headers) }

    it "answers 200 and forbids caching" do
      expect([ response.status, response.headers["Cache-Control"] ]).to eq([ 200, "private, no-store" ])
    end

    it "answers the count and the present tracks the library lacks" do
      expect(json).to eq("reported" => 3, "missing" => [ track_json(missing) ])
    end

    it "stores the keys for the token's device" do
      expect(stored_keys).to contain_exactly("youtube:dQw4w9WgXcQ", "youtube:oHg5SJYRHA0", "local:7f3a91")
    end
  end

  context "when sent again with a smaller library" do
    before do
      request!(headers)
      put api_v1_music_inventory_path, params: { keys: [] }, headers:, as: :json
    end

    it "replaces the set" do
      expect(stored_keys).to be_empty
    end

    it "answers every present track as missing" do
      expect(json).to eq("reported" => 0, "missing" => [ track_json(held), track_json(missing) ])
    end
  end

  context "with duplicates" do
    let(:body) { { keys: [ "youtube:dQw4w9WgXcQ", "youtube:dQw4w9WgXcQ" ] } }

    before { request!(headers) }

    it "drops them" do
      expect([ json["reported"], stored_keys ]).to eq([ 1, [ "youtube:dQw4w9WgXcQ" ] ])
    end
  end

  context "with a malformed key" do
    let(:body) { { keys: [ "youtube:dQw4w9WgXcQ", "not a key" ] } }

    before { request!(headers) }

    it "answers 422 inventory_invalid naming the first bad key" do
      expect([ response.status, json ]).to eq([ 422, error_body("inventory_invalid", "Invalid key at 1", index: 1, key: "not a key") ])
    end

    it "stores nothing" do
      expect(stored_keys).to be_empty
    end
  end

  context "with an element that is an object" do
    let(:body) { { keys: [ { key: "youtube:dQw4w9WgXcQ" } ] } }

    before { request!(headers) }

    it "answers 422 inventory_invalid with the element as sent" do
      expect([ response.status, json ]).to eq([ 422, error_body("inventory_invalid", "Invalid key at 0", index: 0, key: { key: "youtube:dQw4w9WgXcQ" }) ])
    end
  end

  context "with more keys than the limit" do
    let(:body) { { keys: Array.new(20_001) { |index| "local:#{index}" } } }

    before { request!(headers) }

    it "answers 422 inventory_too_large" do
      expect([ response.status, json ]).to eq([ 422, error_body("inventory_too_large", "More than 20000 keys", limit: 20_000) ])
    end
  end

  context "without keys" do
    let(:body) { { library: [] } }

    before { request!(headers) }

    it "answers 400 bad_request" do
      expect([ response.status, json ]).to eq([ 400, error_body("bad_request", "Missing or malformed parameters") ])
    end
  end

  context "with keys that are not a list" do
    let(:body) { { keys: "youtube:dQw4w9WgXcQ" } }

    before { request!(headers) }

    it "answers 400 bad_request" do
      expect(response).to have_http_status(:bad_request)
    end
  end
end
