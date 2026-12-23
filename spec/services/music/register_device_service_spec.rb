require "rails_helper"

RSpec.describe Music::RegisterDeviceService do
  subject(:call) { described_class.call(api_token, fcm_token:, app_version:) }

  let_it_be(:api_token) { create(:api_token) }

  let(:fcm_token) { "eYk3:APA91b-token" }
  let(:app_version) { "1.7.0" }
  let(:device) { api_token.reload.music_device }

  def invalid(errors)
    raise_error(described_class::Invalid, "Invalid device") { |error| expect(error.errors).to eq(errors) }
  end

  context "with a device that never reported" do
    it "creates the device with the token" do
      freeze_time do
        call
        expect(device).to have_attributes(fcm_token:, fcm_token_registered_at: Time.current, app_version: "1.7.0")
      end
    end

    it "returns the device" do
      expect(call).to eq(device)
    end
  end

  context "with a device that reported its inventory" do
    let!(:existing) { create(:music_device, api_token:, inventory_reported_at: 1.hour.ago, fcm_token: "old", app_version: "1.6.0") }

    it "replaces the token on the same row" do
      call
      expect(existing.reload).to have_attributes(fcm_token:, app_version: "1.7.0")
    end

    it "keeps the inventory time" do
      expect { call }.not_to(change { existing.reload.inventory_reported_at })
    end
  end

  context "without an app version" do
    let(:app_version) { nil }

    before { create(:music_device, api_token:, app_version: "1.6.0") }

    it "stores none" do
      call
      expect(device.app_version).to be_nil
    end
  end

  context "when another API token holds the same push token" do
    let!(:other) { create(:music_device, fcm_token:, fcm_token_registered_at: 1.day.ago, app_version: "1.6.0") }

    it "moves the token here" do
      call
      expect([ other.reload.fcm_token, other.fcm_token_registered_at, device.fcm_token ]).to eq([ nil, nil, fcm_token ])
    end

    it "keeps the other device's version" do
      call
      expect(other.reload.app_version).to eq("1.6.0")
    end

    it "stamps the other device's change" do
      freeze_time do
        call
        expect(other.reload.updated_at).to eq(Time.current)
      end
    end
  end

  context "when another API token holds another push token" do
    let!(:other) { create(:music_device, fcm_token: "other-token") }

    it "leaves it" do
      call
      expect(other.reload.fcm_token).to eq("other-token")
    end
  end

  context "when the push token is registered again by the same API token" do
    before { create(:music_device, api_token:, fcm_token:) }

    it "keeps it" do
      call
      expect(device.fcm_token).to eq(fcm_token)
    end
  end

  context "with the longest push token" do
    let(:fcm_token) { "a" * 4096 }

    it "stores it" do
      call
      expect(device.fcm_token.length).to eq(4096)
    end
  end

  context "with the longest app version" do
    let(:app_version) { "1" * 32 }

    it "stores it" do
      call
      expect(device.app_version.length).to eq(32)
    end
  end

  {
    "a missing push token" => [ nil, "blank" ],
    "an empty push token" => [ "", "blank" ],
    "a push token too long" => [ "a" * 4097, "too_long" ],
    "a push token that is not a string" => [ 42, "invalid" ]
  }.each do |description, (value, error)|
    context "with #{description}" do
      let(:fcm_token) { value }

      it "refuses it with #{error}" do
        expect { call }.to invalid(fcm_token: [ error ])
      end

      it "stores nothing" do
        expect { suppress(described_class::Invalid) { call } }.not_to change(MusicDevice, :count)
      end
    end
  end

  {
    "an app version too long" => [ "1" * 33, "too_long" ],
    "an app version that is not a string" => [ 17, "invalid" ]
  }.each do |description, (value, error)|
    context "with #{description}" do
      let(:app_version) { value }

      it "refuses it with #{error}" do
        expect { call }.to invalid(app_version: [ error ])
      end
    end
  end

  context "with both fields wrong" do
    let(:fcm_token) { "" }
    let(:app_version) { 17 }

    it "names both" do
      expect { call }.to invalid(fcm_token: [ "blank" ], app_version: [ "invalid" ])
    end
  end
end
