require "rails_helper"

RSpec.describe "API v1: the music device" do
  include_context "with the music API"

  let(:device) { api_token.reload.music_device }

  describe "PUT /api/v1/music/device" do
    let(:body) { { fcm_token: "eYk3:APA91b-token", app_version: "1.7.0" } }

    def request!(request_headers)
      put api_v1_music_device_path, params: body, headers: request_headers, as: :json
    end

    it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

    context "with a token" do
      before do
        freeze_time
        request!(headers)
      end

      after { unfreeze_time }

      it "answers 200 and forbids caching" do
        expect([ response.status, response.headers["Cache-Control"] ]).to eq([ 200, "private, no-store" ])
      end

      it "answers that the device gets pushes" do
        expect(json).to eq("device" => { "push" => true, "registered_at" => Time.current.utc.iso8601(3) })
      end

      it "stores the token for the API token's device" do
        expect(device).to have_attributes(fcm_token: "eYk3:APA91b-token", app_version: "1.7.0")
      end
    end

    context "when another API token sent the same push token" do
      let_it_be(:other_token) { create(:api_token, user: judge) }

      before do
        put api_v1_music_device_path, params: body, headers: { "Authorization" => "Bearer #{other_token.value}" }, as: :json
        request!(headers)
      end

      it "moves the push token to this device" do
        expect([ other_token.reload.music_device.fcm_token, device.fcm_token ]).to eq([ nil, "eYk3:APA91b-token" ])
      end
    end

    context "with an empty push token" do
      let(:body) { { fcm_token: "" } }

      before { request!(headers) }

      it "answers 422 device_invalid" do
        expect([ response.status, json ]).to eq([ 422, error_body("device_invalid", "Invalid device", errors: { fcm_token: [ "blank" ] }) ])
      end
    end

    context "without a push token" do
      let(:body) { { app_version: "1.7.0" } }

      before { request!(headers) }

      it "answers 422 device_invalid" do
        expect([ response.status, json ]).to eq([ 422, error_body("device_invalid", "Invalid device", errors: { fcm_token: [ "blank" ] }) ])
      end
    end

    context "with an app version too long" do
      let(:body) { { fcm_token: "t", app_version: "1" * 33 } }

      before { request!(headers) }

      it "answers 422 device_invalid" do
        expect([ response.status, json ]).to eq([ 422, error_body("device_invalid", "Invalid device", errors: { app_version: [ "too_long" ] }) ])
      end
    end
  end

  describe "DELETE /api/v1/music/device" do
    def request!(request_headers)
      delete api_v1_music_device_path, headers: request_headers, as: :json
    end

    it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

    context "with a registered device" do
      before do
        create(:music_device, api_token:, fcm_token: "eYk3", fcm_token_registered_at: 1.hour.ago, inventory_reported_at: 1.hour.ago)
        request!(headers)
      end

      it "answers 204 and forbids caching" do
        expect([ response.status, response.body, response.headers["Cache-Control"] ]).to eq([ 204, "", "private, no-store" ])
      end

      it "drops the push token and keeps the device" do
        expect(device).to have_attributes(fcm_token: nil, fcm_token_registered_at: nil, inventory_reported_at: be_present)
      end
    end

    context "without a device" do
      before { request!(headers) }

      it "answers 204" do
        expect(response.status).to eq(204)
      end

      it "creates none" do
        expect(device).to be_nil
      end
    end
  end
end
