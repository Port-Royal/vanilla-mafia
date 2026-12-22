require "rails_helper"

RSpec.describe "API v1: music playlist changes" do
  include_context "with the music API"

  let_it_be(:playlist) { create(:music_playlist, music_source: create(:music_source, user: judge), external_id: "PLx0sYbCqOb8") }
  let_it_be(:added_track) { create(:music_track, music_playlist: playlist) }
  let_it_be(:gone_track) { create(:music_track, :gone, music_playlist: playlist) }
  let_it_be(:added) { create(:music_change, music_track: added_track, kind: "added", cause: "playlist") }
  let_it_be(:others) { create(:music_change) }
  let_it_be(:gone) { create(:music_change, music_track: gone_track, kind: "gone", cause: "removal") }

  let(:params) { {} }
  let(:cursors) { json.fetch("changes").map { it.fetch("cursor") } }

  def request!(request_headers)
    get api_v1_music_changes_path, params:, headers: request_headers
  end

  it_behaves_like "an API v1 endpoint behind a token", toggle: "music_sync"

  context "without a cursor" do
    before { request!(headers) }

    it "answers 200 and forbids caching" do
      expect([ response.status, response.headers["Cache-Control"] ]).to eq([ 200, "private, no-store" ])
    end

    it "answers every change of the user, in cursor order" do
      expect(cursors).to eq([ added.id.to_s, gone.id.to_s ])
    end

    it "describes each change with its playlist and track" do
      expect(json.dig("changes", 1)).to eq(
        "cursor" => gone.id.to_s, "kind" => "gone", "cause" => "removal", "at" => gone.created_at.utc.iso8601(3),
        "playlist" => { "service" => "youtube", "external_id" => "PLx0sYbCqOb8" }, "track" => track_json(gone_track)
      )
    end

    it "answers the last change as the next cursor, with nothing more" do
      expect(json.slice("next_cursor", "has_more")).to eq("next_cursor" => gone.id.to_s, "has_more" => false)
    end
  end

  [ "", "0" ].each do |since|
    context "with since #{since.inspect}" do
      let(:params) { { since: } }

      before { request!(headers) }

      it "answers every change" do
        expect(cursors).to eq([ added.id.to_s, gone.id.to_s ])
      end
    end
  end

  context "with a cursor" do
    let(:params) { { since: added.id.to_s } }

    before { request!(headers) }

    it "answers the changes after it" do
      expect(cursors).to eq([ gone.id.to_s ])
    end
  end

  context "with a cursor in leading zeros" do
    let(:params) { { since: "000#{added.id}" } }

    before { request!(headers) }

    it "reads it as a decimal number" do
      expect(cursors).to eq([ gone.id.to_s ])
    end
  end

  context "with nothing new" do
    let(:params) { { since: gone.id.to_s } }

    before { request!(headers) }

    it "answers no changes and echoes the cursor" do
      expect(json).to eq("changes" => [], "next_cursor" => gone.id.to_s, "has_more" => false)
    end
  end

  context "with a cursor of the newest change ever issued, of another user" do
    let!(:newest) { create(:music_change) }
    let(:params) { { since: newest.id.to_s } }

    before { request!(headers) }

    it "answers no changes" do
      expect(json).to eq("changes" => [], "next_cursor" => newest.id.to_s, "has_more" => false)
    end
  end

  context "with a limit below the number of changes" do
    let(:params) { { limit: "1" } }

    before { request!(headers) }

    it "answers that many and says there are more" do
      expect([ cursors, json["next_cursor"], json["has_more"] ]).to eq([ [ added.id.to_s ], added.id.to_s, true ])
    end
  end

  context "with a limit equal to the number of changes" do
    let(:params) { { limit: "2" } }

    before { request!(headers) }

    it "answers them all and says there are no more" do
      expect([ cursors.size, json["has_more"] ]).to eq([ 2, false ])
    end
  end

  context "with the largest limit" do
    let(:params) { { limit: "500" } }

    before { request!(headers) }

    it "answers 200" do
      expect(response).to have_http_status(:ok)
    end
  end

  context "with more changes than the default limit" do
    before do
      MusicChange.insert_all!(Array.new(200) do
        { user_id: judge.id, music_playlist_id: playlist.id, music_track_id: added_track.id, kind: "added", cause: "playlist", created_at: Time.current }
      end)
      request!(headers)
    end

    it "answers 200 changes and says there are more" do
      expect([ cursors.size, json["has_more"] ]).to eq([ 200, true ])
    end
  end

  shared_examples "an invalid parameter" do |parameter|
    it "answers 422 invalid_parameter naming #{parameter}" do
      expect([ response.status, json ]).to eq([ 422, error_body("invalid_parameter", "Invalid #{parameter}", parameter:) ])
    end
  end

  [ "abc", "-1", "1.5", " 1", "1e3", "0x10", "1_0" ].each do |since|
    context "with since #{since.inspect}" do
      let(:params) { { since: } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "since"
    end
  end

  context "when the user has no changes" do
    let(:headers) { { "Authorization" => "Bearer #{create(:api_token, user: create(:user, :judge)).value}" } }

    before { request!(headers) }

    it "answers no changes from cursor 0" do
      expect(json).to eq("changes" => [], "next_cursor" => "0", "has_more" => false)
    end
  end

  context "with a cursor with a leading zero and a digit above 7" do
    let(:params) { { since: "09", limit: "08" } }

    before do
      allow(MusicChange).to receive(:last_issued_id).and_return(100)
      request!(headers)
    end

    it "reads both as decimal numbers" do
      expect([ response.status, json["next_cursor"] ]).to eq([ 200, "9" ])
    end
  end

  context "with limit given as a list" do
    let(:params) { { limit: [ "1" ] } }

    before { request!(headers) }

    it_behaves_like "an invalid parameter", "limit"
  end

  context "with since given as a list" do
    let(:params) { { since: [ "1" ] } }

    before { request!(headers) }

    it_behaves_like "an invalid parameter", "since"
  end

  [ "0", "501", "abc", "-1", "2.5" ].each do |limit|
    context "with limit #{limit.inspect}" do
      let(:params) { { limit: } }

      before { request!(headers) }

      it_behaves_like "an invalid parameter", "limit"
    end
  end

  context "with both since and limit wrong" do
    let(:params) { { since: "x", limit: "0" } }

    before { request!(headers) }

    it_behaves_like "an invalid parameter", "since"
  end

  describe "cursor expiry" do
    let(:expired_body) { error_body("cursor_expired", "The cursor is past the last change") }

    context "with a cursor above the highest id ever issued" do
      let(:params) { { since: (others.id + gone.id).to_s } }

      before { request!(headers) }

      it "answers 410 cursor_expired" do
        expect([ response.status, json ]).to eq([ 410, expired_body ])
      end
    end

    context "with a cursor just above the highest id ever issued" do
      let(:params) { { since: (gone.id + 1).to_s } }

      before { request!(headers) }

      it "answers 410" do
        expect(response).to have_http_status(:gone)
      end
    end

    context "with a huge cursor" do
      let(:params) { { since: "9" * 40 } }

      before { request!(headers) }

      it "answers 410" do
        expect(response).to have_http_status(:gone)
      end
    end

    context "when the newest changes were deleted" do
      let(:deleted_id) { gone.id }

      before { MusicChange.where(id: deleted_id).delete_all }

      context "with the cursor of a deleted change" do
        let(:params) { { since: deleted_id.to_s } }

        before { request!(headers) }

        it "answers no changes" do
          expect([ response.status, json["changes"] ]).to eq([ 200, [] ])
        end
      end

      context "with a cursor above it" do
        let(:params) { { since: (deleted_id + 1).to_s } }

        before { request!(headers) }

        it "answers 410" do
          expect(response).to have_http_status(:gone)
        end
      end
    end
  end
end
