require "rails_helper"

RSpec.describe "API v1: followed music playlists" do
  include_context "with the music API"

  let_it_be(:source) { create(:music_source, user: judge, account_name: "Mr. Wolf") }
  let_it_be(:playlist) do
    create(:music_playlist, music_source: source, external_id: "PLx0sYbCqOb8", title: "Мафия — вечер",
                            last_synced_at: Time.utc(2026, 12, 21, 17, 40, 2.118r))
  end

  def request!(request_headers)
    get api_v1_music_playlists_path, headers: request_headers
  end

  it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

  context "with a followed playlist" do
    let_it_be(:later) { create(:music_track, music_playlist: playlist, first_seen_at: 1.hour.ago, isrc: "USRC17607839") }
    let_it_be(:earlier) { create(:music_track, music_playlist: playlist, first_seen_at: 2.hours.ago) }
    let_it_be(:unavailable) { create(:music_track, :unavailable, music_playlist: playlist, first_seen_at: later.first_seen_at) }
    let_it_be(:gone) { create(:music_track, :gone, music_playlist: playlist, first_seen_at: 3.hours.ago) }

    before { request!(headers) }

    it "answers 200 with JSON" do
      expect([ response.status, response.media_type ]).to eq([ 200, "application/json" ])
    end

    it "forbids caching" do
      expect(response.headers["Cache-Control"]).to eq("private, no-store")
    end

    it "describes the playlist, its source and its present and unavailable tracks in stored order" do
      expect(json.fetch("playlists")).to eq([
        { "service" => "youtube", "external_id" => "PLx0sYbCqOb8", "title" => "Мафия — вечер",
          "url" => "https://music.youtube.com/playlist?list=PLx0sYbCqOb8",
          "source" => { "account_name" => "Mr. Wolf", "state" => "active", "can_remove" => true },
          "state" => "ok", "last_synced_at" => "2026-12-21T17:40:02.118Z", "last_read_error" => nil, "last_read_failed_at" => nil,
          "tracks" => [ track_json(earlier), track_json(later), track_json(unavailable) ] }
      ])
    end

    it "carries the track's ISRC" do
      expect(json.dig("playlists", 0, "tracks", 1, "isrc")).to eq("USRC17607839")
    end

    it "answers cursor 0 without changes" do
      expect(json.fetch("cursor")).to eq("0")
    end
  end

  context "with a failing read of a source that needs a reconnect" do
    before do
      source.update!(state: :needs_reconnect)
      playlist.update!(state: :missing, last_read_error: "playlist_not_found", last_read_failed_at: Time.utc(2026, 12, 21, 18, 0, 0.5r))
      request!(headers)
    end

    it "reports both states and the failure" do
      expect(json.dig("playlists", 0).slice("state", "last_read_error", "last_read_failed_at", "source"))
        .to eq("state" => "missing", "last_read_error" => "playlist_not_found", "last_read_failed_at" => "2026-12-21T18:00:00.500Z",
               "source" => { "account_name" => "Mr. Wolf", "state" => "needs_reconnect", "can_remove" => true })
    end
  end

  context "when the service cannot remove" do
    before do
      allow(Music::Connector::Youtube).to receive(:capabilities)
        .and_return(Music::Connector::Capabilities.new(remove: false, isrc: false, duration: true))
      request!(headers)
    end

    it "says so" do
      expect(json.dig("playlists", 0, "source", "can_remove")).to be(false)
    end
  end

  context "with changes" do
    let_it_be(:track) { create(:music_track, music_playlist: playlist) }
    let_it_be(:first) { create(:music_change, music_track: track) }
    let_it_be(:last) { create(:music_change, music_track: track) }
    let_it_be(:others) { create(:music_change) }

    before { request!(headers) }

    it "answers the user's last change as the cursor" do
      expect(json.fetch("cursor")).to eq(last.id.to_s)
    end
  end

  context "with an unfollowed playlist and a source without a followed playlist" do
    before do
      create(:music_playlist, :unfollowed, music_source: source)
      playlist.update!(unfollowed_at: Time.current)
      request!(headers)
    end

    it "lists no playlist" do
      expect(json).to eq("cursor" => "0", "playlists" => [])
    end
  end

  context "with a playlist of another user" do
    before do
      create(:music_track, music_playlist: create(:music_playlist))
      request!(headers)
    end

    it "lists only the user's own" do
      expect(json.fetch("playlists").map { it["external_id"] }).to eq([ "PLx0sYbCqOb8" ])
    end
  end

  context "when only the music_sync toggle is on" do
    before do
      FeatureToggle.find_by!(key: "live_protocol").update!(enabled: false)
      request!(headers)
    end

    it "answers 200" do
      expect(response).to have_http_status(:ok)
    end
  end
end
