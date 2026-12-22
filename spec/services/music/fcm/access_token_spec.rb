require "rails_helper"

RSpec.describe Music::Fcm::AccessToken do
  include_context "with FCM configured"

  let(:token_url) { "https://oauth2.googleapis.com/token" }
  let(:sent_form) { [] }

  # Not a subject: the examples fetch more than once.
  def fetch
    described_class.fetch(fcm_account)
  end

  def decode(segment)
    JSON.parse(Base64.urlsafe_decode64(segment))
  end

  before do
    stub_request(:post, token_url).to_return do |request|
      sent_form << URI.decode_www_form(request.body).to_h
      { status: 200, body: { access_token: "fcm-access-#{sent_form.size}", expires_in: 3599 }.to_json }
    end
  end

  it "answers the access token" do
    expect(fetch).to eq("fcm-access-1")
  end

  describe "the assertion" do
    let(:form) { sent_form.first }
    let(:segments) { form.fetch("assertion").split(".") }
    let(:signature) { Base64.urlsafe_decode64(segments[2]) }

    before do
      freeze_time
      fetch
    end

    after { unfreeze_time }

    it "asks for a JWT bearer grant" do
      expect(form.fetch("grant_type")).to eq("urn:ietf:params:oauth:grant-type:jwt-bearer")
    end

    it "is an RS256 JWT" do
      expect(decode(segments[0])).to eq("alg" => "RS256", "typ" => "JWT")
    end

    it "claims the messaging scope for the service account, for an hour" do
      expect(decode(segments[1])).to eq("iss" => "push@vm-music.iam.gserviceaccount.com",
                                        "scope" => "https://www.googleapis.com/auth/firebase.messaging",
                                        "aud" => token_url, "iat" => Time.current.to_i, "exp" => 1.hour.from_now.to_i)
    end

    it "encodes its segments without padding" do
      expect(form.fetch("assertion")).not_to include("=")
    end

    it "is signed with the account's key" do
      expect(fcm_key.public_key.verify(OpenSSL::Digest.new("SHA256"), signature, segments.first(2).join("."))).to be(true)
    end
  end

  context "when fetched again within its hour" do
    before do
      freeze_time
      fetch
      travel 58.minutes
    end

    after { travel_back }

    it "answers the cached token" do
      expect([ fetch, sent_form.size ]).to eq([ "fcm-access-1", 1 ])
    end
  end

  context "when fetched within a minute of its expiry" do
    before do
      freeze_time
      fetch
      travel 3599.seconds - 1.minute
    end

    after { travel_back }

    it "asks for a new one" do
      expect([ fetch, sent_form.size ]).to eq([ "fcm-access-2", 2 ])
    end
  end

  context "when fetched after its expiry" do
    before do
      freeze_time
      fetch
      travel 2.hours
    end

    after { travel_back }

    it "asks for a new one" do
      expect(fetch).to eq("fcm-access-2")
    end
  end

  context "when reset" do
    before do
      fetch
      described_class.reset!
    end

    it "asks for a new one" do
      expect(fetch).to eq("fcm-access-2")
    end
  end

  context "when the token endpoint fails" do
    before { stub_request(:post, token_url).to_return(status: 503, body: "") }

    it "raises a transient error" do
      expect { fetch }.to raise_error(Music::Connector::Transient, "HTTP 503") { |error| expect(error.code).to eq("fcm_auth_unavailable") }
    end
  end

  context "when Google refuses the account" do
    before { stub_request(:post, token_url).to_return(status: 400, body: { error: "invalid_grant", error_description: "Invalid JWT Signature." }.to_json) }

    it "raises a credentials error naming Google's answer" do
      expect { fetch }.to raise_error(Music::Fcm::CredentialsError, "invalid_grant: Invalid JWT Signature.")
    end
  end

  context "when the refusal has no description" do
    before { stub_request(:post, token_url).to_return(status: 400, body: { error: "invalid_grant" }.to_json) }

    it "names the error alone" do
      expect { fetch }.to raise_error(Music::Fcm::CredentialsError, "invalid_grant: ")
    end
  end

  context "when the refusal has no error code" do
    before { stub_request(:post, token_url).to_return(status: 400, body: { error_description: "Bad Request" }.to_json) }

    it "names the description alone" do
      expect { fetch }.to raise_error(Music::Fcm::CredentialsError, ": Bad Request")
    end
  end

  context "when the refusal cannot be read" do
    before { stub_request(:post, token_url).to_return(status: 401, body: "<html>") }

    it "raises a credentials error naming the status" do
      expect { fetch }.to raise_error(Music::Fcm::CredentialsError, "HTTP 401")
    end
  end

  context "when the answer has an empty token" do
    before { stub_request(:post, token_url).to_return(status: 200, body: { access_token: "", expires_in: 3599 }.to_json) }

    it "raises a credentials error" do
      expect { fetch }.to raise_error(Music::Fcm::CredentialsError, "no access token")
    end
  end

  context "when the answer has no token" do
    before { stub_request(:post, token_url).to_return(status: 200, body: { expires_in: 3599 }.to_json) }

    it "raises a credentials error" do
      expect { fetch }.to raise_error(Music::Fcm::CredentialsError, "no access token")
    end
  end
end
