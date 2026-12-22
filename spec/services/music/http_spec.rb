require "rails_helper"

RSpec.describe Music::Http do
  let(:uri) { URI("https://api.example.test/things?a=1") }

  describe ".get" do
    before { stub_request(:get, "https://api.example.test/things?a=1").with(headers: { "Authorization" => "Bearer t" }).to_return(status: 200, body: "ok") }

    it "returns the response" do
      expect(described_class.get(uri, headers: { "Authorization" => "Bearer t" }).body).to eq("ok")
    end
  end

  describe ".post_form" do
    before { stub_request(:post, "https://api.example.test/things?a=1").with(body: { "x" => "1" }).to_return(status: 201, body: "made") }

    it "posts the form" do
      expect(described_class.post_form(uri, "x" => "1").code).to eq("201")
    end
  end

  describe ".post_json" do
    before do
      stub_request(:post, "https://api.example.test/things?a=1")
        .with(body: '{"x":"1"}', headers: { "Content-Type" => "application/json", "Authorization" => "Bearer t" })
        .to_return(status: 200, body: "sent")
    end

    let(:headers) { { "Authorization" => "Bearer t" } }

    it "posts the body as JSON" do
      expect(described_class.post_json(uri, { x: "1" }, headers:).body).to eq("sent")
    end

    it "leaves the caller's headers alone" do
      described_class.post_json(uri, { x: "1" }, headers:)
      expect(headers).to eq("Authorization" => "Bearer t")
    end

    context "without headers" do
      before { stub_request(:post, "https://api.example.test/things?a=1").with(body: "{}").to_return(status: 200, body: "bare") }

      it "posts the body as JSON" do
        expect(described_class.post_json(uri, {}).body).to eq("bare")
      end
    end
  end

  describe ".delete" do
    context "with headers" do
      before { stub_request(:delete, "https://api.example.test/things?a=1").with(headers: { "Authorization" => "Bearer t" }).to_return(status: 204, body: "") }

      it "deletes" do
        expect(described_class.delete(uri, headers: { "Authorization" => "Bearer t" }).code).to eq("204")
      end
    end

    context "without headers" do
      before { stub_request(:delete, "https://api.example.test/things?a=1").to_return(status: 204, body: "") }

      it "deletes" do
        expect(described_class.delete(uri).code).to eq("204")
      end
    end
  end

  describe "timeouts" do
    let(:http) { instance_double(Net::HTTP, request: Net::HTTPOK.new("1.1", "200", "OK")) }

    before { allow(Net::HTTP).to receive(:start).and_yield(http) }

    it "opens within 5 s and reads within 15 s over TLS" do
      described_class.get(uri)
      expect(Net::HTTP).to have_received(:start).with("api.example.test", 443, use_ssl: true, open_timeout: 5, read_timeout: 15)
    end

    it "speaks plain HTTP to an http URL" do
      described_class.get(URI("http://api.example.test/x"))
      expect(Net::HTTP).to have_received(:start).with("api.example.test", 80, use_ssl: false, open_timeout: 5, read_timeout: 15)
    end
  end

  describe "other errors" do
    before { stub_request(:get, "https://api.example.test/things?a=1").to_raise(ArgumentError.new("bug")) }

    it "lets them through" do
      expect { described_class.get(uri) }.to raise_error(ArgumentError, "bug")
    end
  end

  describe "the network error message" do
    before { stub_request(:get, "https://api.example.test/things?a=1").to_raise(SocketError.new("getaddrinfo failed")) }

    it "names the error" do
      expect { described_class.get(uri) }.to raise_error(Music::Connector::Transient, "SocketError: getaddrinfo failed")
    end
  end

  describe "network errors" do
    [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError, EOFError ].each do |error|
      context "with #{error}" do
        before { stub_request(:get, "https://api.example.test/things?a=1").to_raise(error) }

        it "raises Transient with the network_error code" do
          expect { described_class.get(uri) }.to raise_error(Music::Connector::Transient) { |e| expect(e.code).to eq("network_error") }
        end
      end
    end
  end
end
