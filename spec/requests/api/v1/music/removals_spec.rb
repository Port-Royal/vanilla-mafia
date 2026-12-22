require "rails_helper"

RSpec.describe "API v1: music removals" do
  include_context "with the music API"
  include ActiveJob::TestHelper

  let_it_be(:source) { create(:music_source, user: judge) }
  let_it_be(:playlist) { create(:music_playlist, music_source: source) }
  let_it_be(:track) { create(:music_track, music_playlist: playlist, key: "youtube:oHg5SJYRHA0") }

  let(:client_id) { "c0a8f2de-41d7-4b8f-a5b2-5f1f7a3f0c11" }
  let(:body) { { client_id:, key: "youtube:oHg5SJYRHA0", requested_at: "2026-12-21T17:55:40.000Z" } }
  let(:stored) { judge.music_removals.find_by!(client_id:) }

  def removal_json(status: "pending", outcome: nil, attempts: 0, completed_at: nil)
    { "removal" => { "client_id" => client_id, "key" => "youtube:oHg5SJYRHA0", "status" => status, "outcome" => outcome,
                     "attempts" => attempts, "requested_at" => "2026-12-21T17:55:40.000Z", "completed_at" => completed_at } }
  end

  describe "POST /api/v1/music/removals" do
    def request!(request_headers)
      post api_v1_music_removals_path, params: body, headers: request_headers, as: :json
    end

    it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

    context "with a new request for a known track" do
      it "answers 202 with the pending removal" do
        request!(headers)
        expect([ response.status, json ]).to eq([ 202, removal_json ])
      end

      it "forbids caching" do
        request!(headers)
        expect(response.headers["Cache-Control"]).to eq("private, no-store")
      end

      it "enqueues the removal job" do
        expect { request!(headers) }.to have_enqueued_job(Music::RemoveTrackJob)
      end

      it "records the device that asked" do
        request!(headers)
        expect(stored.api_token).to eq(api_token)
      end
    end

    context "with a track already gone" do
      before do
        track.update!(state: :gone, item_ids: [])
        travel_to(Time.utc(2026, 12, 21, 18, 0, 0.25r), with_usec: true) { request!(headers) }
      end

      it "answers 202 with the removal done as already gone" do
        expect([ response.status, json ]).to eq([ 202, removal_json(status: "done", outcome: "already_gone", completed_at: "2026-12-21T18:00:00.250Z") ])
      end
    end

    context "with a known client_id" do
      before do
        create(:music_removal, user: judge, music_track: track, client_id:, status: "failed", outcome: "forbidden", attempts: 0,
                               requested_at: Time.utc(2026, 12, 21, 17, 55, 40), completed_at: Time.utc(2026, 12, 21, 18, 1, 0))
      end

      it "answers 200 with the stored removal, whatever the body says" do
        body[:key] = "garbage"
        request!(headers)
        expect([ response.status, json ]).to eq([ 200, removal_json(status: "failed", outcome: "forbidden", completed_at: "2026-12-21T18:01:00.000Z") ])
      end

      it "enqueues nothing" do
        expect { request!(headers) }.not_to have_enqueued_job
      end
    end

    context "when the same client_id is inserted by a request running at the same time" do
      before do
        allow(MusicRemoval).to receive(:create!).and_wrap_original do |original, **attributes|
          original.call(**attributes)
          raise ActiveRecord::RecordNotUnique
        end
        request!(headers)
      end

      it "answers 200 with the stored removal" do
        expect([ response.status, json.dig("removal", "client_id") ]).to eq([ 200, client_id ])
      end
    end

    context "without a client_id" do
      before do
        body.delete(:client_id)
        request!(headers)
      end

      it "answers 422 removal_invalid" do
        expect([ response.status, json ]).to eq([ 422, error_body("removal_invalid", "Invalid removal", errors: { client_id: [ "blank" ] }) ])
      end
    end

    context "without a key" do
      before do
        body.delete(:key)
        request!(headers)
      end

      it "answers 422 removal_invalid" do
        expect([ response.status, json ]).to eq([ 422, error_body("removal_invalid", "Invalid removal", errors: { key: [ "blank" ] }) ])
      end
    end

    context "without requested_at" do
      before do
        body.delete(:requested_at)
        request!(headers)
      end

      it "answers 202 without the time" do
        expect([ response.status, json.dig("removal", "requested_at") ]).to eq([ 202, nil ])
      end
    end

    context "with a client_id longer than 64 characters" do
      let(:client_id) { "x" * 65 }

      before { request!(headers) }

      it "answers 422 removal_invalid" do
        expect(json).to eq(error_body("removal_invalid", "Invalid removal", errors: { client_id: [ "too_long" ] }))
      end
    end

    context "with a client_id that is not a string" do
      let(:client_id) { 42 }

      before { request!(headers) }

      it "answers 422 removal_invalid" do
        expect(json).to eq(error_body("removal_invalid", "Invalid removal", errors: { client_id: [ "invalid" ] }))
      end
    end

    context "with a malformed key" do
      before do
        body[:key] = "youtube"
        request!(headers)
      end

      it "answers 422 removal_invalid" do
        expect([ response.status, json ]).to eq([ 422, error_body("removal_invalid", "Invalid removal", errors: { key: [ "invalid" ] }) ])
      end
    end

    context "with an unknown track" do
      before do
        body[:key] = "youtube:dQw4w9WgXcQ"
        request!(headers)
      end

      it "answers 422 unknown_track" do
        expect([ response.status, json ]).to eq([ 422, error_body("unknown_track", "Not a track of a followed playlist", key: "youtube:dQw4w9WgXcQ") ])
      end
    end

    context "with a track of an unfollowed playlist" do
      before do
        playlist.update!(unfollowed_at: Time.current)
        request!(headers)
      end

      it "answers 422 unknown_track" do
        expect([ response.status, json.dig("error", "code") ]).to eq([ 422, "unknown_track" ])
      end
    end

    context "when a retry comes after a disconnect" do
      before do
        create(:music_removal, user: judge, music_track: track, client_id:)
        source.destroy!
        request!(headers)
      end

      it "answers 422 unknown_track" do
        expect([ response.status, json.dig("error", "code") ]).to eq([ 422, "unknown_track" ])
      end
    end

    context "when the service cannot remove" do
      before do
        allow(Music::Connector::Youtube).to receive(:capabilities)
          .and_return(Music::Connector::Capabilities.new(remove: false, isrc: false, duration: true))
        request!(headers)
      end

      it "answers 409 removal_not_supported" do
        expect([ response.status, json ]).to eq([ 409, error_body("removal_not_supported", "The service cannot remove tracks", service: "youtube") ])
      end
    end
  end

  describe "GET /api/v1/music/removals/:client_id" do
    let(:requested) { client_id }

    def request!(request_headers)
      get api_v1_music_removal_path(requested), headers: request_headers
    end

    before do
      create(:music_removal, user: judge, music_track: track, client_id:, attempts: 2, requested_at: Time.utc(2026, 12, 21, 17, 55, 40))
    end

    it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

    context "with a client_id the user sent" do
      before { request!(headers) }

      it "answers 200 with the removal" do
        expect([ response.status, json ]).to eq([ 200, removal_json(attempts: 2) ])
      end

      it "forbids caching" do
        expect(response.headers["Cache-Control"]).to eq("private, no-store")
      end
    end

    context "with a client_id holding dots" do
      let(:client_id) { "queue.item.7" }

      before { request!(headers) }

      it "finds it" do
        expect(json.dig("removal", "client_id")).to eq("queue.item.7")
      end
    end

    context "with a client_id the user never sent" do
      let(:requested) { "unknown" }

      before { request!(headers) }

      it "answers 404 not_found" do
        expect([ response.status, json ]).to eq([ 404, error_body("not_found", "Not found") ])
      end
    end

    context "with a client_id of another user" do
      let(:requested) { "theirs" }

      before do
        create(:music_removal, client_id: "theirs")
        request!(headers)
      end

      it "answers 404 not_found" do
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
