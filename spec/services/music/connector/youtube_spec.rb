require "rails_helper"

RSpec.describe Music::Connector::Youtube do
  let_it_be(:source) { create(:music_source, access_token: "ya29.live", access_token_expires_at: 10.years.from_now) }
  let(:connector) { described_class.new(source) }
  let(:api) { "https://www.googleapis.com/youtube/v3" }
  let(:auth) { { "Authorization" => "Bearer ya29.live" } }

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
        stub_request(:get, "#{list_url}&pageToken=p2").to_return(status: 200, body: { items: [], nextPageToken: "p2" }.to_json)
      end

      it "raises an incomplete read" do
        expect { connector.list_playlists }.to raise_error(Music::Connector::Transient, "page token p2 seen twice") { |e| expect(e.code).to eq("incomplete_read") }
      end
    end

    describe "errors" do
      def stub_error(status, reason = nil, headers: {})
        body = reason ? { error: { code: status, errors: [ { reason: } ] } }.to_json : ""
        stub_request(:get, list_url).to_return(status:, body:, headers:)
      end

      it "maps quotaExceeded to QuotaExceeded until midnight in Los Angeles" do
        stub_error(403, "quotaExceeded")
        travel_to Time.utc(2026, 12, 22, 12) do
          expect { connector.list_playlists }.to raise_error(Music::Connector::QuotaExceeded, "quotaExceeded") { |e| expect(e.retry_at).to eq(Time.utc(2026, 12, 23, 8)) }
        end
      end

      it "maps rateLimitExceeded to RateLimited" do
        stub_error(403, "rateLimitExceeded")
        expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited, "rateLimitExceeded") { |e| expect(e.retry_after).to eq(60) }
      end

      it "maps userRateLimitExceeded to RateLimited" do
        stub_error(403, "userRateLimitExceeded")
        expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited)
      end

      it "maps 429 to RateLimited with Retry-After" do
        stub_error(429, headers: { "Retry-After" => "17" })
        expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited) { |e| expect(e.retry_after).to eq(17) }
      end

      it "waits a minute when Retry-After is a date" do
        stub_error(429, headers: { "Retry-After" => "Wed, 23 Dec 2026 07:28:00 GMT" })
        expect { connector.list_playlists }.to raise_error(Music::Connector::RateLimited) { |e| expect(e.retry_after).to eq(60) }
      end

      it "reads the reason of the first error" do
        stub_request(:get, list_url).to_return(status: 403, body: { error: { errors: [ { reason: "quotaExceeded" }, { reason: "other" } ] } }.to_json)
        expect { connector.list_playlists }.to raise_error(Music::Connector::QuotaExceeded)
      end

      it "maps 5xx to Transient" do
        stub_error(502)
        expect { connector.list_playlists }.to raise_error(Music::Connector::Transient, "HTTP 502")
      end

      it "maps another 4xx to an error coded by its reason" do
        stub_error(403, "channelClosed")
        expect { connector.list_playlists }.to raise_error(Music::Connector::Error, "HTTP 403 channelClosed") { |e| expect([ e.class, e.code ]).to eq([ Music::Connector::Error, "channel_closed" ]) }
      end

      it "maps another 4xx without a reason to its status" do
        stub_error(400)
        expect { connector.list_playlists }.to raise_error(Music::Connector::Error) { |e| expect(e.code).to eq("http_400") }
      end

      it "maps an error body without details to its status" do
        stub_request(:get, list_url).to_return(status: 400, body: "{}")
        expect { connector.list_playlists }.to raise_error(Music::Connector::Error) { |e| expect(e.code).to eq("http_400") }
      end

      it "maps a broken success body to Transient" do
        stub_request(:get, list_url).to_return(status: 200, body: "<html>")
        expect { connector.list_playlists }.to raise_error(Music::Connector::Transient, "unreadable YouTube response") { |e| expect(e.code).to eq("invalid_response") }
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
