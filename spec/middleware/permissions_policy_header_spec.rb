require "rails_helper"

RSpec.describe PermissionsPolicyHeader do
  let(:downstream_status) { 200 }
  let(:downstream_headers) { {} }
  let(:downstream_body) { [ "ok" ] }
  let(:downstream_response) { [ downstream_status, downstream_headers, downstream_body ] }
  let(:app) { ->(_env) { downstream_response } }
  let(:middleware) { described_class.new(app) }

  describe "#call" do
    let(:result) { middleware.call({}) }
    let(:status) { result[0] }
    let(:headers) { result[1] }
    let(:body) { result[2] }
    let(:policy_keys) { headers.keys.grep(/permissions-policy/i) }

    it "returns the downstream status unchanged" do
      expect(status).to eq(200)
    end

    it "returns the downstream body unchanged" do
      expect(body).to eq([ "ok" ])
    end

    it "sets the Permissions-Policy header" do
      expect(headers["permissions-policy"]).to eq(described_class::HEADER_VALUE)
    end

    # A plain Hash keeps every key as given: a mixed-case one would sit beside the lowercase one Rack 3 requires.
    it "adds a single lowercase key" do
      expect(policy_keys).to eq([ "permissions-policy" ])
    end

    context "when the downstream response already carries the header" do
      let(:downstream_headers) { { "permissions-policy" => "camera=(self)" } }

      it "does not overwrite it" do
        expect(headers["permissions-policy"]).to eq("camera=(self)")
      end

      it "does not add a second one" do
        expect(policy_keys).to eq([ "permissions-policy" ])
      end
    end

    # Rack::Attack answers a throttled request itself, with a plain Hash of headers.
    context "with a Rack::Attack throttled response" do
      let(:downstream_status) { 429 }
      let(:downstream_headers) { { "content-type" => "text/plain" } }
      let(:downstream_body) { [ "Retry later\n" ] }

      it { expect(status).to eq(429) }
      it { expect(headers["permissions-policy"]).to eq(described_class::HEADER_VALUE) }
      it { expect(policy_keys).to eq([ "permissions-policy" ]) }
      it { expect(headers["content-type"]).to eq("text/plain") }
    end

    context "with a captured env" do
      let(:input_env) { { "PATH_INFO" => "/foo" } }
      let(:captured) { [] }
      let(:app) do
        lambda do |env|
          captured << env
          downstream_response
        end
      end

      before { middleware.call(input_env) }

      it "passes the rack env unchanged to the downstream app" do
        expect(captured).to contain_exactly(equal(input_env))
      end
    end
  end

  describe "HEADER_NAME" do
    it { expect(described_class::HEADER_NAME).to eq("permissions-policy") }
  end

  describe "HEADER_VALUE" do
    # Browsers read the header as a comma-separated list of features.
    it "joins the features into one comma-separated value" do
      expect(described_class::HEADER_VALUE).to eq(
        "camera=(), microphone=(), geolocation=(), gyroscope=(), usb=(), payment=(), fullscreen=(self)"
      )
    end

    it "disables camera access" do
      expect(described_class::HEADER_VALUE).to include("camera=()")
    end

    it "disables microphone access" do
      expect(described_class::HEADER_VALUE).to include("microphone=()")
    end

    it "disables geolocation access" do
      expect(described_class::HEADER_VALUE).to include("geolocation=()")
    end

    it "disables gyroscope access" do
      expect(described_class::HEADER_VALUE).to include("gyroscope=()")
    end

    it "disables USB access" do
      expect(described_class::HEADER_VALUE).to include("usb=()")
    end

    it "disables payment access" do
      expect(described_class::HEADER_VALUE).to include("payment=()")
    end

    it "restricts fullscreen to same origin" do
      expect(described_class::HEADER_VALUE).to include("fullscreen=(self)")
    end

    it "is frozen" do
      expect(described_class::HEADER_VALUE).to be_frozen
    end
  end
end
