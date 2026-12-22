require "rails_helper"

RSpec.describe Music::Connector::Youtube do
  let_it_be(:source) { create(:music_source, access_token: "ya29.live", access_token_expires_at: 10.years.from_now) }
  let(:connector) { described_class.new(source) }
  let(:api) { "https://www.googleapis.com/youtube/v3" }
  let(:auth) { { "Authorization" => "Bearer ya29.live" } }

  def recorded(name) = file_fixture("music/youtube/#{name}.json").read

  def items_url(playlist_id, page_token = nil)
    url = "#{api}/playlistItems?part=snippet,contentDetails,status&playlistId=#{playlist_id}&maxResults=50"
    page_token ? "#{url}&pageToken=#{page_token}" : url
  end

  describe "class" do
    it "serves youtube" do
      expect(described_class.service).to eq("youtube")
    end

    it "removes, has durations, has no ISRC" do
      expect(described_class.capabilities).to eq(Music::Connector::Capabilities.new(remove: true, isrc: false, duration: true))
    end

    it "asks for the full youtube scope" do
      expect(described_class.scope).to eq("https://www.googleapis.com/auth/youtube")
    end

    it "is a connector" do
      expect(described_class.superclass).to eq(Music::Connector::Base)
    end

    it "uses Google OAuth" do
      expect(described_class.oauth).to be_a(Music::GoogleOauth)
    end

    it "links a track to YouTube Music" do
      expect(described_class.track_url("dQw4w9WgXcQ")).to eq("https://music.youtube.com/watch?v=dQw4w9WgXcQ")
    end

    it "links a playlist to YouTube Music" do
      expect(described_class.playlist_url("PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG"))
        .to eq("https://music.youtube.com/playlist?list=PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG")
    end
  end

  describe "#list_playlists" do
    def playlist(id, title, count)
      { id:, snippet: { title: }, contentDetails: { itemCount: count } }
    end

    let(:list_url) { "#{api}/playlists?part=snippet,contentDetails&mine=true&maxResults=50" }

    context "with two pages" do
      before do
        stub_request(:get, list_url).with(headers: auth)
          .to_return(status: 200, body: { items: [ playlist("PL1", "Вечер мафии", 142) ], nextPageToken: "p2" }.to_json)
        stub_request(:get, "#{list_url}&pageToken=p2").with(headers: auth)
          .to_return(status: 200, body: { items: [ playlist("PL2", "Финалы", 12) ] }.to_json)
      end

      it "returns every playlist of the account in order" do
        expect(connector.list_playlists).to eq([
          Music::Connector::PlaylistRef.new(external_id: "PL1", title: "Вечер мафии", item_count: 142),
          Music::Connector::PlaylistRef.new(external_id: "PL2", title: "Финалы", item_count: 12)
        ])
      end
    end

    context "with three pages" do
      before do
        stub_request(:get, list_url).to_return(status: 200, body: { items: [ playlist("PL1", "А", 1) ], nextPageToken: "p2" }.to_json)
        stub_request(:get, "#{list_url}&pageToken=p2").to_return(status: 200, body: { items: [ playlist("PL2", "Б", 2) ], nextPageToken: "p3" }.to_json)
        stub_request(:get, "#{list_url}&pageToken=p3").to_return(status: 200, body: { items: [ playlist("PL3", "В", 3) ] }.to_json)
      end

      it "reads them all" do
        expect(connector.list_playlists.map(&:external_id)).to eq(%w[PL1 PL2 PL3])
      end
    end

    context "with an empty page token" do
      before do
        stub_request(:get, list_url).to_return(status: 200, body: { items: [ playlist("PL1", "А", 1) ], nextPageToken: "" }.to_json)
      end

      it "stops" do
        expect(connector.list_playlists.map(&:external_id)).to eq(%w[PL1])
      end
    end

    context "with a playlist without content details" do
      before { stub_request(:get, list_url).to_return(status: 200, body: { items: [ { id: "PL1", snippet: { title: "А" } } ] }.to_json) }

      it "leaves the count unknown" do
        expect(connector.list_playlists.first.item_count).to be_nil
      end
    end

    context "without items" do
      before { stub_request(:get, list_url).to_return(status: 200, body: { pageInfo: { totalResults: 0 } }.to_json) }

      it "returns no playlists" do
        expect(connector.list_playlists).to eq([])
      end
    end

    context "when a page token comes back" do
      before do
        stub_request(:get, list_url).to_return(status: 200, body: { items: [], nextPageToken: "p2" }.to_json)
        # Answered once: a connector that asked again would loop forever.
        stub_request(:get, "#{list_url}&pageToken=p2").to_return(status: 200, body: { items: [], nextPageToken: "p2" }.to_json)
          .then.to_raise(RuntimeError.new("asked for p2 again"))
      end

      it "raises an incomplete read" do
        expect { connector.list_playlists }.to raise_error(Music::Connector::Transient, "page token p2 seen twice") { |e| expect(e.code).to eq("incomplete_read") }
      end
    end

    describe "errors" do
      def error_response(status, reason = nil, headers: {})
        body = reason ? { error: { code: status, errors: [ { reason: } ] } }.to_json : ""
        { status:, body:, headers: }
      end

      let(:failure) { error_response(403, "quotaExceeded") }

      before { stub_request(:get, list_url).to_return(failure) }

      context "with quotaExceeded" do
        around { |example| travel_to(Time.utc(2026, 12, 22, 12)) { example.run } }

        it "maps quotaExceeded to QuotaExceeded until midnight in Los Angeles" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::QuotaExceeded, "quotaExceeded") { |e| expect(e.retry_at).to eq(Time.utc(2026, 12, 23, 8)) }
        end
      end

      context "with rateLimitExceeded" do
        let(:failure) { error_response(403, "rateLimitExceeded") }

        it "maps rateLimitExceeded to RateLimited" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited, "rateLimitExceeded") { |e| expect(e.retry_after).to eq(60) }
        end
      end

      context "with userRateLimitExceeded" do
        let(:failure) { error_response(403, "userRateLimitExceeded") }

        it "maps userRateLimitExceeded to RateLimited" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited)
        end
      end

      context "with a 429 and Retry-After in seconds" do
        let(:failure) { error_response(429, headers: { "Retry-After" => "17" }) }

        it "maps 429 to RateLimited with Retry-After" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited) { |e| expect(e.retry_after).to eq(17) }
        end
      end

      context "with a 429 and Retry-After as a date" do
        let(:failure) { error_response(429, headers: { "Retry-After" => "Wed, 23 Dec 2026 07:28:00 GMT" }) }

        it "waits a minute when Retry-After is a date" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited) { |e| expect(e.retry_after).to eq(60) }
        end
      end

      context "with several errors" do
        let(:failure) { { status: 403, body: { error: { errors: [ { reason: "quotaExceeded" }, { reason: "other" } ] } }.to_json } }

        it "reads the reason of the first error" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::QuotaExceeded)
        end
      end

      context "with a 5xx" do
        let(:failure) { error_response(502) }

        it "maps 5xx to Transient" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::Transient, "HTTP 502")
        end
      end

      context "with another 4xx" do
        let(:failure) { error_response(403, "channelClosed") }

        it "maps another 4xx to an error coded by its reason" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::Error, "HTTP 403 channelClosed") { |e| expect([ e.class, e.code ]).to eq([ Music::Connector::Error, "channel_closed" ]) }
        end
      end

      context "with another 4xx without a reason" do
        let(:failure) { error_response(400) }

        it "maps another 4xx without a reason to its status" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::Error) { |e| expect(e.code).to eq("http_400") }
        end
      end

      context "with an error body without details" do
        let(:failure) { { status: 400, body: "{}" } }

        it "maps an error body without details to its status" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::Error) { |e| expect(e.code).to eq("http_400") }
        end
      end

      context "with a broken success body" do
        let(:failure) { { status: 200, body: "<html>" } }

        it "maps a broken success body to Transient" do
          expect { connector.list_playlists }.to raise_error(Music::Connector::Transient, "unreadable YouTube response") { |e| expect(e.code).to eq("invalid_response") }
        end
      end
    end

    context "when the access token was refused" do
      let(:oauth) { instance_double(Music::GoogleOauth) }

      before do
        allow(described_class).to receive(:oauth).and_return(oauth)
        allow(oauth).to receive(:refresh).and_return(
          Music::Connector::Token.new(access_token: "ya29.next", refresh_token: nil, expires_at: 1.hour.from_now, scopes: "s")
        )
        stub_request(:get, list_url).with(headers: auth).to_return(status: 401, body: "")
        stub_request(:get, list_url).with(headers: { "Authorization" => "Bearer ya29.next" })
          .to_return(status: 200, body: { items: [ playlist("PL1", "А", 3) ] }.to_json)
      end

      it "refreshes and reads again" do
        expect(connector.list_playlists.map(&:external_id)).to eq(%w[PL1])
      end
    end
  end

  describe "#read_playlist" do
    let(:title_url) { "#{api}/playlists?part=snippet&id=PLmafiaEvening" }
    let(:videos_query) { { part: "contentDetails", id: "h_D3VFfhvs4,B9VSGjaAWX8,pRiVaTe0001,dElEtEd0001,wfF0zHeU3Zs" } }
    let(:snapshot) { connector.read_playlist("PLmafiaEvening") }

    def item(video_id, item_ids, artist, title, duration_ms, playable: true)
      Music::Connector::Item.new(key: "youtube:#{video_id}", external_id: video_id, item_ids:, artist:, title:, duration_ms:, isrc: nil, playable:)
    end

    def with_entry(fixture_name, index, &)
      JSON.parse(recorded(fixture_name)).tap { |page| yield page.fetch("items").fetch(index) }.to_json
    end

    before do
      stub_request(:get, title_url).with(headers: auth).to_return(status: 200, body: recorded("playlists_by_id"))
      stub_request(:get, items_url("PLmafiaEvening")).with(headers: auth).to_return(status: 200, body: recorded("playlist_items_page_1"))
      stub_request(:get, items_url("PLmafiaEvening", "EAAaBlBUOkNBTQ")).with(headers: auth).to_return(status: 200, body: recorded("playlist_items_page_2"))
      stub_request(:get, "#{api}/videos").with(query: videos_query, headers: auth).to_return(status: 200, body: recorded("videos_content_details"))
    end

    context "with a recorded playlist of two pages" do
      it "returns the playlist with one item per video, in playlist order, read now" do
        freeze_time do
          expect(snapshot).to eq(Music::Connector::Snapshot.new(
            external_id: "PLmafiaEvening", title: "Вечер мафии", read_at: Time.current,
            items: [
              item("h_D3VFfhvs4", %w[UExtYWZpYS4wMQ UExtYWZpYS4wNQ], "Michael Jackson", "Smooth Criminal", 258_000),
              item("B9VSGjaAWX8", %w[UExtYWZpYS4wMg], "Кино", "Группа крови", 287_000),
              item("pRiVaTe0001", %w[UExtYWZpYS4wMw], nil, "Private video", nil, playable: false),
              item("dElEtEd0001", %w[UExtYWZpYS4wNA], nil, "Deleted video", nil, playable: false),
              item("wfF0zHeU3Zs", %w[UExtYWZpYS4wNg], "Ludwig van Beethoven", "Für Elise - Remastered", 175_000)
            ]
          ))
        end
      end

      it "does not log a count mismatch" do
        allow(Rails.logger).to receive(:warn)
        snapshot
        expect(Rails.logger).not_to have_received(:warn)
      end
    end

    context "when totalResults counts more than the pages list" do
      before do
        page = JSON.parse(recorded("playlist_items_page_1")).deep_merge("pageInfo" => { "totalResults" => 7 })
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body: page.to_json)
        allow(Rails.logger).to receive(:warn)
      end

      it "logs the mismatch" do
        snapshot
        expect(Rails.logger).to have_received(:warn).with("YouTube playlist PLmafiaEvening: read 6 items, totalResults 7")
      end

      it "still returns the complete read" do
        expect(snapshot.items.size).to eq(5)
      end
    end

    context "without pageInfo" do
      before do
        page = JSON.parse(recorded("playlist_items_page_1")).except("pageInfo")
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body: page.to_json)
        allow(Rails.logger).to receive(:warn)
      end

      it "logs nothing" do
        snapshot
        expect(Rails.logger).not_to have_received(:warn)
      end
    end

    context "with a private video whose owner is still known" do
      before do
        body = with_entry("playlist_items_page_1", 2) { |entry| entry["snippet"]["videoOwnerChannelTitle"] = "Someone" }
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body:)
      end

      it "is not playable" do
        expect(snapshot.items.find { _1.external_id == "pRiVaTe0001" }.playable).to be(false)
      end
    end

    context "with a Topic channel title that looks like Artist - Title" do
      it "keeps the title whole and takes the artist from the channel" do
        expect(snapshot.items.last).to have_attributes(artist: "Ludwig van Beethoven", title: "Für Elise - Remastered")
      end
    end

    context "with a title of three parts on an ordinary channel" do
      before do
        body = with_entry("playlist_items_page_1", 1) { |entry| entry["snippet"]["title"] = "Кино - Группа крови - Live" }
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body:)
      end

      it "splits at the first dash" do
        expect(snapshot.items.second).to have_attributes(artist: "Кино", title: "Группа крови - Live")
      end
    end

    context "with an ordinary channel and a plain title" do
      before do
        body = with_entry("playlist_items_page_1", 1) { |entry| entry["snippet"]["title"] = "Группа крови" }
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body:)
      end

      it "takes the artist from the channel" do
        expect(snapshot.items.second).to have_attributes(artist: "Kino Official", title: "Группа крови")
      end
    end

    context "with a channel named like a Topic in the middle" do
      before do
        body = with_entry("playlist_items_page_1", 1) do |entry|
          entry["snippet"].merge!("title" => "Группа крови", "videoOwnerChannelTitle" => "Kino - Topic fans")
        end
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body:)
      end

      it "keeps the channel name" do
        expect(snapshot.items.second.artist).to eq("Kino - Topic fans")
      end
    end

    context "when some durations are known" do
      let(:videos_query) { { part: "contentDetails", id: "h_D3VFfhvs4,dElEtEd0001" } }

      let(:snapshot) { connector.read_playlist("PLmafiaEvening", known_durations: Set["B9VSGjaAWX8", "pRiVaTe0001", "wfF0zHeU3Zs"]) }

      before do
        body = JSON.parse(recorded("videos_content_details")).tap { |page| page["items"].select! { _1["id"] == "h_D3VFfhvs4" } }
        stub_request(:get, "#{api}/videos").with(query: videos_query).to_return(status: 200, body: body.to_json)
      end

      it "asks only for the others" do
        expect(snapshot.items.map(&:duration_ms)).to eq([ 258_000, nil, nil, nil, nil ])
      end
    end

    context "when every duration is known" do
      let(:snapshot) { connector.read_playlist("PLmafiaEvening", known_durations: Set.new(videos_query[:id].split(","))) }

      it "does not call videos.list" do
        snapshot
        expect(a_request(:get, %r{/videos})).not_to have_been_made
      end
    end

    context "with more than 50 videos" do
      let(:entries) { Array.new(51) { |n| { id: "item#{n}", snippet: { title: "T", videoOwnerChannelTitle: "C" }, contentDetails: { videoId: format("v%010d", n) }, status: { privacyStatus: "public" } } } }
      let(:ids) { entries.map { _1.dig(:contentDetails, :videoId) } }

      before do
        stub_request(:get, items_url("PLmafiaEvening")).to_return(status: 200, body: { items: entries }.to_json)
        stub_request(:get, "#{api}/videos").with(query: { part: "contentDetails", id: ids.first(50).join(",") })
          .to_return(status: 200, body: { items: [ { id: ids.first, contentDetails: { duration: "PT1S" } } ] }.to_json)
        stub_request(:get, "#{api}/videos").with(query: { part: "contentDetails", id: ids.last })
          .to_return(status: 200, body: { items: [ { id: ids.last, contentDetails: { duration: "PT2S" } } ] }.to_json)
      end

      it "asks for 50 at a time" do
        expect(snapshot.items.values_at(0, 50).map(&:duration_ms)).to eq([ 1000, 2000 ])
      end
    end

    describe "durations" do
      let(:duration_details) { { duration: "PT1H2M3S" } }

      before do
        stub_request(:get, "#{api}/videos").with(query: videos_query)
          .to_return(status: 200, body: { items: [ { id: "h_D3VFfhvs4", contentDetails: duration_details } ] }.to_json)
      end

      context "with hours" do
        it "reads them" do
          expect(snapshot.items.first.duration_ms).to eq(3_723_000)
        end
      end

      context "with a fraction of a second" do
        let(:duration_details) { { duration: "PT1.5S" } }

        it "keeps it" do
          expect(snapshot.items.first.duration_ms).to eq(1500)
        end
      end

      context "with an unreadable duration" do
        let(:duration_details) { { duration: "forever" } }

        it "leaves it unknown" do
          expect(snapshot.items.first.duration_ms).to be_nil
        end
      end

      context "without a duration" do
        let(:duration_details) { {} }

        it "leaves it unknown" do
          expect(snapshot.items.first.duration_ms).to be_nil
        end
      end
    end

    context "when the durations call fails" do
      before { stub_request(:get, "#{api}/videos").with(query: videos_query).to_return(status: 503, body: "") }

      it "fails the read" do
        expect { snapshot }.to raise_error(Music::Connector::Transient, "HTTP 503")
      end
    end

    context "when a page token comes back" do
      before do
        stub_request(:get, items_url("PLmafiaEvening", "EAAaBlBUOkNBTQ")).to_return(status: 200, body: { items: [], nextPageToken: "EAAaBlBUOkNBTQ" }.to_json)
          .then.to_raise(RuntimeError.new("asked for the page again"))
      end

      it "raises an incomplete read" do
        expect { snapshot }.to raise_error(Music::Connector::Transient) { |e| expect(e.code).to eq("incomplete_read") }
      end
    end

    context "when the playlist is not among the account's playlists" do
      before { stub_request(:get, title_url).to_return(status: 200, body: recorded("playlists_by_id_empty")) }

      it "raises PlaylistNotFound" do
        expect { snapshot }.to raise_error(Music::Connector::PlaylistNotFound, "playlist PLmafiaEvening not found") { |e| expect(e.code).to eq("playlist_not_found") }
      end
    end

    describe "errors" do
      let(:failing_url) { items_url("PLmafiaEvening") }
      let(:failure) { { status: 404, body: recorded("playlist_not_found") } }

      before { stub_request(:get, failing_url).to_return(failure) }

      context "with playlistNotFound" do
        it "raises PlaylistNotFound" do
          expect { snapshot }.to raise_error(Music::Connector::PlaylistNotFound, "HTTP 404 playlistNotFound") { |e| expect(e.code).to eq("playlist_not_found") }
        end
      end

      context "with playlistItemsNotAccessible" do
        let(:failure) { { status: 403, body: recorded("playlist_items_not_accessible") } }

        it "raises PlaylistNotFound" do
          expect { snapshot }.to raise_error(Music::Connector::PlaylistNotFound, "HTTP 403 playlistItemsNotAccessible")
        end
      end

      context "with forbidden" do
        let(:failure) { { status: 403, body: recorded("forbidden") } }

        it "raises a plain error" do
          expect { snapshot }.to raise_error(Music::Connector::Error) { |e| expect([ e.class, e.code ]).to eq([ Music::Connector::Error, "forbidden" ]) }
        end
      end

      context "with a 5xx on the first page" do
        let(:failure) { { status: 503, body: "" } }

        it "raises Transient without calling the read incomplete" do
          expect { snapshot }.to raise_error(Music::Connector::Transient, "HTTP 503") { |e| expect(e.code).to eq("transient") }
        end
      end

      context "with a 5xx on a later page" do
        let(:failing_url) { items_url("PLmafiaEvening", "EAAaBlBUOkNBTQ") }
        let(:failure) { { status: 503, body: "" } }

        it "raises an incomplete read that keeps the cause" do
          expect { snapshot }.to raise_error(Music::Connector::Transient, "HTTP 503") { |e| expect(e.code).to eq("incomplete_read") }
        end
      end

      context "with a network error on a later page" do
        let(:failing_url) { items_url("PLmafiaEvening", "EAAaBlBUOkNBTQ") }

        before { stub_request(:get, items_url("PLmafiaEvening", "EAAaBlBUOkNBTQ")).to_raise(SocketError.new("getaddrinfo failed")) }

        it "raises an incomplete read that keeps the cause" do
          expect { snapshot }.to raise_error(Music::Connector::Transient, "SocketError: getaddrinfo failed") { |e| expect(e.code).to eq("incomplete_read") }
        end
      end

      context "with quotaExceeded on a later page" do
        let(:failing_url) { items_url("PLmafiaEvening", "EAAaBlBUOkNBTQ") }
        let(:failure) { { status: 403, body: recorded("quota_exceeded") } }

        around { |example| travel_to(Time.utc(2026, 7, 1, 6, 59)) { example.run } }

        it "raises QuotaExceeded until midnight in Los Angeles" do
          expect { snapshot }.to raise_error(Music::Connector::QuotaExceeded) { |e| expect(e.retry_at).to eq(Time.utc(2026, 7, 1, 7)) }
        end
      end
    end
  end

  describe "#remove" do
    let(:track) { Music::Connector::Item.new(key: "youtube:h_D3VFfhvs4", external_id: "h_D3VFfhvs4", item_ids: %w[UExtYWZpYS4wMQ UExtYWZpYS4wNQ], artist: nil, title: "T", duration_ms: nil, isrc: nil, playable: true) }
    let(:remove) { connector.remove("PLmafiaEvening", track) }

    def delete_url(item_id) = "#{api}/playlistItems?id=#{item_id}"

    context "when both occurrences are there" do
      before do
        stub_request(:delete, delete_url("UExtYWZpYS4wMQ")).with(headers: auth).to_return(status: 204, body: "")
        stub_request(:delete, delete_url("UExtYWZpYS4wNQ")).with(headers: auth).to_return(status: 204, body: "")
      end

      it "deletes each playlist item" do
        expect(remove).to eq(Music::Connector::RemoveResult.new(outcome: :removed, removed_item_ids: %w[UExtYWZpYS4wMQ UExtYWZpYS4wNQ]))
      end
    end

    describe "errors" do
      let(:failure) { { status: 403, body: recorded("forbidden") } }

      before do
        stub_request(:delete, delete_url("UExtYWZpYS4wMQ")).to_return(failure)
        stub_request(:delete, delete_url("UExtYWZpYS4wNQ")).to_return(status: 204, body: "")
      end

      context "with forbidden" do
        it "raises Forbidden" do
          expect { remove }.to raise_error(Music::Connector::Forbidden, "HTTP 403 forbidden") { |e| expect(e.code).to eq("forbidden") }
        end
      end

      context "with playlistItemsNotAccessible" do
        let(:failure) { { status: 403, body: recorded("playlist_items_not_accessible") } }

        it "raises Forbidden" do
          expect { remove }.to raise_error(Music::Connector::Forbidden, "HTTP 403 playlistItemsNotAccessible")
        end
      end

      context "with quotaExceeded" do
        let(:failure) { { status: 403, body: recorded("quota_exceeded") } }

        around { |example| travel_to(Time.utc(2026, 12, 22, 8)) { example.run } }

        it "raises QuotaExceeded" do
          expect { remove }.to raise_error(Music::Connector::QuotaExceeded) { |e| expect(e.retry_at).to eq(Time.utc(2026, 12, 23, 8)) }
        end
      end

      context "with another 404" do
        let(:failure) { { status: 404, body: recorded("playlist_not_found") } }

        it "raises a plain error" do
          expect { remove }.to raise_error(Music::Connector::Error, "HTTP 404 playlistNotFound") { |e| expect(e.class).to eq(Music::Connector::Error) }
        end
      end

      context "with a 5xx" do
        let(:failure) { { status: 500, body: "" } }

        it "raises Transient" do
          expect { remove }.to raise_error(Music::Connector::Transient, "HTTP 500")
        end
      end
    end

    context "when the access token was refused" do
      let(:oauth) { instance_double(Music::GoogleOauth) }

      before do
        allow(described_class).to receive(:oauth).and_return(oauth)
        allow(oauth).to receive(:refresh).and_return(
          Music::Connector::Token.new(access_token: "ya29.next", refresh_token: nil, expires_at: 1.hour.from_now, scopes: "s")
        )
        stub_request(:delete, delete_url("UExtYWZpYS4wMQ")).with(headers: auth).to_return(status: 401, body: "")
        stub_request(:delete, delete_url("UExtYWZpYS4wMQ")).with(headers: { "Authorization" => "Bearer ya29.next" }).to_return(status: 204, body: "")
        stub_request(:delete, delete_url("UExtYWZpYS4wNQ")).with(headers: { "Authorization" => "Bearer ya29.next" }).to_return(status: 204, body: "")
      end

      it "refreshes and deletes again" do
        expect(remove.removed_item_ids).to eq(%w[UExtYWZpYS4wMQ UExtYWZpYS4wNQ])
      end
    end
  end

  it_behaves_like "a music connector" do
    def stub_read(playlist_id, entries)
      stub_request(:get, "#{api}/playlists?part=snippet&id=#{playlist_id}").to_return(status: 200, body: { items: [ { id: playlist_id, snippet: { title: "P" } } ] }.to_json)
      pages = entries.each_slice(2).to_a.presence || [ [] ]
      pages.each_with_index do |page, index|
        next_token = "t#{index + 1}" if index < pages.size - 1
        stub_request(:get, items_url(playlist_id, ("t#{index}" unless index.zero?))).to_return(status: 200, body: items_page(page, next_token))
      end
      stub_request(:get, %r{\A#{api}/videos\?}).to_return(status: 200, body: { items: [] }.to_json)
    end

    def stub_failed_page(playlist_id)
      stub_read(playlist_id, [ %w[i1 v1], %w[i2 v2], %w[i3 v3] ])
      stub_request(:get, items_url(playlist_id, "t1")).to_return(status: 503, body: "")
    end

    def stub_removal(item_id, gone:)
      response = gone ? { status: 404, body: recorded("playlist_item_not_found") } : { status: 204, body: "" }
      stub_request(:delete, "#{api}/playlistItems?id=#{item_id}").to_return(response)
    end

    def stub_unauthorized
      stub_request(:any, %r{\A#{api}/}).to_return(status: 401, body: "")
    end

    def items_page(entries, next_token)
      items = entries.map do |item_id, video_id|
        { id: item_id, snippet: { title: "T", videoOwnerChannelTitle: "C" }, contentDetails: { videoId: video_id }, status: { privacyStatus: "public" } }
      end
      { items:, nextPageToken: next_token }.compact.to_json
    end
  end

  describe "#account" do
    let(:channels_url) { "#{api}/channels?part=snippet&mine=true" }

    context "with a channel" do
      before do
        stub_request(:get, channels_url).with(headers: auth)
          .to_return(status: 200, body: { items: [ { id: "UCabc", snippet: { title: "Ведущий Иван" } } ] }.to_json)
      end

      it "returns the channel id and title" do
        expect(connector.account).to eq(Music::Connector::Account.new(account_id: "UCabc", account_name: "Ведущий Иван"))
      end
    end

    context "with several channels" do
      before do
        stub_request(:get, channels_url).to_return(status: 200, body: { items: [
          { id: "UCfirst", snippet: { title: "Первый" } }, { id: "UCsecond", snippet: { title: "Второй" } }
        ] }.to_json)
      end

      it "takes the first" do
        expect(connector.account.account_id).to eq("UCfirst")
      end
    end

    context "without a channel" do
      before { stub_request(:get, channels_url).to_return(status: 200, body: { pageInfo: { totalResults: 0 } }.to_json) }

      it "raises no_channel" do
        expect { connector.account }.to raise_error(Music::Connector::Error, "the account has no YouTube channel") { |e| expect(e.code).to eq("no_channel") }
      end
    end
  end
end
