require "rails_helper"

RSpec.describe Music::Fcm::Sender do
  include_context "with FCM configured"

  subject(:deliver) { described_class.call(device, message) }

  let!(:device) { create(:music_device, fcm_token: "device-token", fcm_token_registered_at: 1.day.ago) }
  let(:message) do
    { "data" => { "type" => "music_changes", "cursor" => "1844", "added" => "1", "gone" => "1" },
      "android" => { "priority" => "high", "collapse_key" => "music_changes", "ttl" => "86400s" } }
  end

  def answer(status, body = {})
    stub_request(:post, fcm_send_url).to_return(status:, body: body.is_a?(String) ? body : body.to_json)
  end

  def fcm_error(status, code, error_code: nil, message: "error", details: [])
    details += [ { "@type" => "type.googleapis.com/google.firebase.fcm.v1.FcmError", "errorCode" => error_code } ] if error_code
    { error: { code: status, message:, status: code, details: } }
  end

  before { allow(Rails.logger).to receive(:error) }

  context "when FCM takes the message" do
    before { answer(200, name: "projects/vm-music/messages/0:1") }

    it "answers sent" do
      expect(deliver).to eq(:sent)
    end

    it "posts the data message to the device's token with the access token" do
      deliver
      expect(a_request(:post, fcm_send_url).with(
               headers: { "Authorization" => "Bearer fcm-access", "Content-Type" => "application/json" },
               body: { message: { token: "device-token", data: message["data"], android: message["android"] } }.to_json
             )).to have_been_made.once
    end

    it "stamps the push time" do
      freeze_time do
        deliver
        expect(device.reload.last_pushed_at).to eq(Time.current)
      end
    end
  end

  shared_examples "a dropped token" do
    it "answers failed" do
      expect(deliver).to eq(:failed)
    end

    it "drops the device's token" do
      deliver
      expect(device.reload).to have_attributes(fcm_token: nil, fcm_token_registered_at: nil)
    end

    it "does not stamp the push time" do
      deliver
      expect(device.reload.last_pushed_at).to be_nil
    end
  end

  shared_examples "a kept token" do |result|
    it "answers #{result}" do
      expect(deliver).to eq(result)
    end

    it "keeps the device's token" do
      deliver
      expect(device.reload.fcm_token).to eq("device-token")
    end
  end

  context "when the token is no longer registered" do
    before { answer(404, fcm_error(404, "NOT_FOUND", error_code: "UNREGISTERED", message: "Requested entity was not found.")) }

    it_behaves_like "a dropped token"
  end

  context "when the token is not a valid token" do
    before do
      answer(400, fcm_error(400, "INVALID_ARGUMENT", error_code: "INVALID_ARGUMENT",
                                                     message: "The registration token is not a valid FCM registration token"))
    end

    it_behaves_like "a dropped token"
  end

  context "when a field violation names the token" do
    before do
      violation = { "@type" => "type.googleapis.com/google.rpc.BadRequest",
                    "fieldViolations" => [ { "field" => "message.token", "description" => "Invalid registration token" } ] }
      answer(400, fcm_error(400, "INVALID_ARGUMENT", error_code: "INVALID_ARGUMENT", message: "Request contains an invalid argument.",
                                                     details: [ violation ]))
    end

    it_behaves_like "a dropped token"
  end

  context "when an invalid argument comes without a message or a field" do
    before do
      answer(400, { error: { code: 400, status: "INVALID_ARGUMENT",
                             details: [ { "@type" => "type.googleapis.com/google.rpc.BadRequest", "fieldViolations" => [ { "description" => "?" } ] } ] } })
    end

    it_behaves_like "a kept token", :failed
  end

  context "when the error body has no error" do
    before { answer(400, {}) }

    it_behaves_like "a kept token", :failed
  end

  context "when another argument is invalid" do
    before do
      violation = { "@type" => "type.googleapis.com/google.rpc.BadRequest",
                    "fieldViolations" => [ { "field" => "message.data[0].value", "description" => "Invalid value" } ] }
      answer(400, fcm_error(400, "INVALID_ARGUMENT", error_code: "INVALID_ARGUMENT", message: "Request contains an invalid argument.",
                                                     details: [ violation ]))
    end

    it_behaves_like "a kept token", :failed

    it "logs an error" do
      deliver
      expect(Rails.logger).to have_received(:error)
        .with({ event: "music.fcm.refused", device_id: device.id, status: 400, detail: "Request contains an invalid argument." }.to_json)
    end
  end

  context "when a violation of another field mentions the registration token" do
    before do
      violation = { "@type" => "type.googleapis.com/google.rpc.BadRequest",
                    "fieldViolations" => [ { "field" => "message.data", "description" => "too long for a registration token message" } ] }
      answer(400, fcm_error(400, "INVALID_ARGUMENT", message: "Request contains an invalid argument.", details: [ violation ]))
    end

    it_behaves_like "a kept token", :failed
  end

  context "when another refusal mentions the registration token" do
    before { answer(403, fcm_error(403, "PERMISSION_DENIED", message: "The registration token belongs to another sender")) }

    it_behaves_like "a kept token", :failed
  end

  context "when the project is not found" do
    before { answer(404, fcm_error(404, "NOT_FOUND", message: "Project not found.")) }

    it_behaves_like "a kept token", :failed
  end

  context "when the error cannot be read" do
    before { answer(400, "<html>") }

    it_behaves_like "a kept token", :failed
  end

  [ 429, 500, 503 ].each do |status|
    context "when FCM answers #{status}" do
      before { answer(status, fcm_error(status, "UNAVAILABLE")) }

      it_behaves_like "a kept token", :retry
    end
  end

  context "when the network fails" do
    before { stub_request(:post, fcm_send_url).to_timeout }

    it_behaves_like "a kept token", :retry
  end

  context "when FCM refuses the server's credentials" do
    before do
      answer(401, fcm_error(401, "UNAUTHENTICATED", message: "Request had invalid authentication credentials."))
    end

    it_behaves_like "a kept token", :failed

    it "logs an error" do
      deliver
      expect(Rails.logger).to have_received(:error).with(include('"status":401'))
    end

    it "forgets the cached access token" do
      2.times { described_class.call(device, message) }
      expect(a_request(:post, "https://oauth2.googleapis.com/token")).to have_been_made.twice
    end
  end

  context "when the service account may not send" do
    before { answer(403, fcm_error(403, "PERMISSION_DENIED", error_code: "SENDER_ID_MISMATCH")) }

    it_behaves_like "a kept token", :failed

    it "keeps the cached access token" do
      2.times { described_class.call(device, message) }
      expect(a_request(:post, "https://oauth2.googleapis.com/token")).to have_been_made.once
    end
  end

  context "when the access token cannot be had for now" do
    before { stub_request(:post, "https://oauth2.googleapis.com/token").to_return(status: 503, body: "") }

    it_behaves_like "a kept token", :retry
  end

  context "when Google refuses the service account" do
    before { stub_request(:post, "https://oauth2.googleapis.com/token").to_return(status: 400, body: { error: "invalid_grant" }.to_json) }

    it_behaves_like "a kept token", :failed

    it "logs an error" do
      deliver
      expect(Rails.logger).to have_received(:error)
        .with({ event: "music.fcm.credentials_refused", device_id: device.id, detail: "invalid_grant: " }.to_json)
    end
  end

  context "when getting the access token breaks otherwise" do
    before { allow(Music::Fcm::AccessToken).to receive(:fetch).and_raise(ArgumentError, "bug") }

    it "raises" do
      expect { deliver }.to raise_error(ArgumentError, "bug")
    end
  end

  context "when the service account cannot be read" do
    before { allow(Music::Fcm).to receive(:service_account).and_raise(Music::Fcm::CredentialsError, "service account: bad key") }

    it_behaves_like "a kept token", :failed

    it "logs an error" do
      deliver
      expect(Rails.logger).to have_received(:error)
        .with({ event: "music.fcm.credentials_refused", device_id: device.id, detail: "service account: bad key" }.to_json)
    end
  end

  context "when FCM is not configured" do
    before { allow(Music::Fcm).to receive(:service_account).and_return(nil) }

    it_behaves_like "a kept token", :failed

    it "calls nothing" do
      deliver
      expect(a_request(:any, /googleapis/)).not_to have_been_made
    end
  end

  context "when the device has no token" do
    before { device.drop_push! }

    it "answers failed" do
      expect(deliver).to eq(:failed)
    end

    it "calls nothing" do
      deliver
      expect(a_request(:any, /googleapis/)).not_to have_been_made
    end
  end
end
