require "rails_helper"

RSpec.describe Music::GoogleOauth do
  subject(:oauth) { described_class.new(client_id: "client-1", client_secret: "secret-1") }

  let(:token_url) { "https://oauth2.googleapis.com/token" }

  describe "#configured?" do
    it "is true with an id and a secret" do
      expect(oauth).to be_configured
    end

    it "is false without an id" do
      expect(described_class.new(client_id: "", client_secret: "secret-1")).not_to be_configured
    end

    it "is false with a blank secret" do
      expect(described_class.new(client_id: "client-1", client_secret: "")).not_to be_configured
    end

    it "keeps the client read-only" do
      expect(oauth).not_to respond_to(:client_id=)
    end

    it "is false without a secret" do
      expect(described_class.new(client_id: "client-1", client_secret: nil)).not_to be_configured
    end
  end

  describe "defaults" do
    around do |example|
      config = Rails.application.config.x.music
      original = [ config.youtube_client_id, config.youtube_client_secret ]
      config.youtube_client_id = "from-config"
      config.youtube_client_secret = "secret-from-config"
      example.run
    ensure
      config.youtube_client_id, config.youtube_client_secret = original
    end

    it "reads the client from the music config" do
      expect(described_class.new).to have_attributes(client_id: "from-config", client_secret: "secret-from-config")
    end
  end

  describe "#authorization_url" do
    let(:url) { URI(oauth.authorization_url(state: "st-1", redirect_uri: "https://site.test/cb", scope: "https://www.googleapis.com/auth/youtube")) }
    let(:query) { Rack::Utils.parse_query(url.query) }

    it "points to Google's consent page" do
      expect("#{url.scheme}://#{url.host}#{url.path}").to eq("https://accounts.google.com/o/oauth2/v2/auth")
    end

    it "asks for an offline code with a fresh consent" do
      expect(query).to eq(
        "client_id" => "client-1", "redirect_uri" => "https://site.test/cb", "response_type" => "code",
        "scope" => "https://www.googleapis.com/auth/youtube", "access_type" => "offline", "prompt" => "consent",
        "state" => "st-1"
      )
    end
  end

  describe "#exchange_code" do
    let(:body) do
      { access_token: "ya29.a", expires_in: 3599, refresh_token: "1//r", scope: "https://www.googleapis.com/auth/youtube",
        token_type: "Bearer" }.to_json
    end

    before do
      stub_request(:post, token_url)
        .with(body: { code: "4/c", redirect_uri: "https://site.test/cb", grant_type: "authorization_code",
                      client_id: "client-1", client_secret: "secret-1" })
        .to_return(status: 200, body:, headers: { "Content-Type" => "application/json" })
    end

    it "returns the tokens" do
      freeze_time do
        expect(oauth.exchange_code("4/c", redirect_uri: "https://site.test/cb")).to eq(
          Music::Connector::Token.new(access_token: "ya29.a", refresh_token: "1//r", expires_at: 3599.seconds.from_now,
                                      scopes: "https://www.googleapis.com/auth/youtube")
        )
      end
    end
  end

  describe "#refresh" do
    let(:refresh) { oauth.refresh("1//r") }
    let(:request) do
      stub_request(:post, token_url).with(body: { refresh_token: "1//r", grant_type: "refresh_token", client_id: "client-1",
                                                  client_secret: "secret-1" })
    end

    context "when Google answers a new access token" do
      before { request.to_return(status: 200, body: { access_token: "ya29.b", expires_in: 3599, scope: "s" }.to_json) }

      it "returns it without a refresh token" do
        freeze_time do
          expect(refresh).to eq(Music::Connector::Token.new(access_token: "ya29.b", refresh_token: nil,
                                                            expires_at: 3599.seconds.from_now, scopes: "s"))
        end
      end
    end

    context "when Google answers without scopes" do
      before { request.to_return(status: 200, body: { access_token: "ya29.b", expires_in: 60 }.to_json) }

      it "returns empty scopes" do
        expect(refresh.scopes).to eq("")
      end
    end

    context "when the grant is gone" do
      before { request.to_return(status: 400, body: { error: "invalid_grant", error_description: "Token has been expired or revoked." }.to_json) }

      it "raises Revoked" do
        expect { refresh }.to raise_error(Music::Connector::Revoked, "Token has been expired or revoked.")
      end
    end

    context "when the client is refused" do
      before { request.to_return(status: 401, body: { error: "invalid_client", error_description: "The OAuth client was not found." }.to_json) }

      it "raises an error coded by Google's error" do
        expect { refresh }.to raise_error(Music::Connector::Error, "The OAuth client was not found.") { |e| expect([ e.class, e.code ]).to eq([ Music::Connector::Error, "invalid_client" ]) }
      end
    end

    context "when Google refuses without an error name" do
      before { request.to_return(status: 400, body: "{}") }

      it "raises a plain error" do
        expect { refresh }.to raise_error(Music::Connector::Error) { |e| expect([ e.class, e.code ]).to eq([ Music::Connector::Error, "error" ]) }
      end
    end

    context "when Google answers 4xx without a JSON body" do
      before { request.to_return(status: 400, body: "<html>") }

      it "raises an oauth_error" do
        expect { refresh }.to raise_error(Music::Connector::Error, "HTTP 400") { |e| expect(e.code).to eq("oauth_error") }
      end
    end

    context "when Google fails" do
      before { request.to_return(status: 503, body: "") }

      it "raises Transient" do
        expect { refresh }.to raise_error(Music::Connector::Transient, "HTTP 503")
      end
    end

    context "when Google answers 200 without an access token" do
      before { request.to_return(status: 200, body: { expires_in: 3599 }.to_json) }

      it "raises Transient" do
        expect { refresh }.to raise_error(Music::Connector::Transient, "incomplete token response") { |e| expect(e.code).to eq("invalid_response") }
      end
    end

    context "when Google answers 200 without an expiry" do
      before { request.to_return(status: 200, body: { access_token: "ya29.b" }.to_json) }

      it "raises Transient" do
        expect { refresh }.to raise_error(Music::Connector::Transient) { |e| expect(e.code).to eq("invalid_response") }
      end
    end

    context "when Google answers 200 with a broken body" do
      before { request.to_return(status: 200, body: "<html>") }

      it "raises Transient" do
        expect { refresh }.to raise_error(Music::Connector::Transient, "unreadable token response") { |e| expect(e.code).to eq("invalid_response") }
      end
    end
  end

  describe "#revoke" do
    let(:request) { stub_request(:post, "https://oauth2.googleapis.com/revoke").with(body: { token: "1//r" }) }

    context "when Google revokes the token" do
      before { request.to_return(status: 200, body: "{}") }

      it "is true" do
        expect(oauth.revoke("1//r")).to be(true)
      end
    end

    context "when the token is already invalid" do
      before { request.to_return(status: 400, body: { error: "invalid_token" }.to_json) }

      it "is true" do
        expect(oauth.revoke("1//r")).to be(true)
      end
    end

    context "when Google refuses for another reason" do
      before { request.to_return(status: 400, body: { error: "unsupported_token_type" }.to_json) }

      it "raises an error coded by Google's error" do
        expect { oauth.revoke("1//r") }.to raise_error(Music::Connector::Error) { |e| expect(e.code).to eq("unsupported_token_type") }
      end
    end

    context "when Google fails" do
      before { request.to_return(status: 500, body: "") }

      it "raises Transient" do
        expect { oauth.revoke("1//r") }.to raise_error(Music::Connector::Transient)
      end
    end
  end
end
