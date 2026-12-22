require "rails_helper"

RSpec.describe Music::RequestRemovalService do
  include ActiveJob::TestHelper

  subject(:call) { described_class.call(user:, api_token:, client_id:, key:, requested_at:) }

  let_it_be(:user) { create(:user, :judge) }
  let_it_be(:api_token) { create(:api_token, user:) }
  let_it_be(:source) { create(:music_source, user:) }
  let_it_be(:playlist) { create(:music_playlist, music_source: source) }
  let_it_be(:track) { create(:music_track, music_playlist: playlist, key: "youtube:oHg5SJYRHA0") }

  let(:client_id) { "c0a8f2de-41d7-4b8f-a5b2-5f1f7a3f0c11" }
  let(:key) { "youtube:oHg5SJYRHA0" }
  let(:requested_at) { "2026-12-21T17:55:40.000Z" }
  let(:removal) { call.removal }

  def invalid_errors
    call
  rescue described_class::Invalid => e
    e.errors
  end

  context "with a new request for a known track" do
    it "creates a pending removal due now" do
      freeze_time do
        expect(removal).to have_attributes(user:, api_token:, music_track: track, client_id:, status: "pending",
                                           outcome: nil, attempts: 0, next_attempt_at: Time.current, completed_at: nil)
      end
    end

    it "keeps the app's time of the deletion" do
      expect(removal.requested_at).to eq(Time.utc(2026, 12, 21, 17, 55, 40))
    end

    it "tells it is new" do
      expect(call.created).to be(true)
    end

    it "enqueues the removal job" do
      expect { call }.to have_enqueued_job(Music::RemoveTrackJob).with(an_instance_of(MusicRemoval))
    end

    it "calls no connector" do
      allow(Music::Connector).to receive(:for)
      call
      expect(Music::Connector).not_to have_received(:for)
    end
  end

  context "with a requested_at that is not a time" do
    let(:requested_at) { "yesterday-ish" }

    it "keeps none" do
      expect(removal.requested_at).to be_nil
    end
  end

  context "with a requested_at that is not a string" do
    let(:requested_at) { 1_766_339_740 }

    it "keeps none" do
      expect(removal.requested_at).to be_nil
    end
  end

  context "with a track already gone" do
    before { track.update!(state: :gone, item_ids: []) }

    it "ends the removal at once as already gone" do
      freeze_time do
        expect(removal).to have_attributes(status: "done", outcome: "already_gone", completed_at: Time.current, next_attempt_at: nil)
      end
    end

    it "tells it is new" do
      expect(call.created).to be(true)
    end

    it "enqueues no job" do
      expect { call }.not_to have_enqueued_job
    end

    it "records no change" do
      expect { call }.not_to change(MusicChange, :count)
    end
  end

  context "with an unavailable track" do
    before { track.update!(state: :unavailable) }

    it "creates a pending removal" do
      expect(removal.status).to eq("pending")
    end
  end

  context "with a source that needs a reconnect" do
    before { source.update!(state: :needs_reconnect) }

    it "accepts the removal" do
      expect([ call.created, removal.status ]).to eq([ true, "pending" ])
    end
  end

  context "with a known client_id" do
    let!(:stored) { create(:music_removal, user:, music_track: track, client_id:, status: "failed", outcome: "forbidden") }

    it "answers the stored removal as it is" do
      expect(removal).to eq(stored)
    end

    it "tells it is a retry" do
      expect(call.created).to be(false)
    end

    it "creates nothing" do
      expect { call }.not_to change(MusicRemoval, :count)
    end

    it "enqueues nothing" do
      expect { call }.not_to have_enqueued_job
    end

    context "when the body is otherwise invalid" do
      let(:key) { "nope" }

      it "still answers the stored removal" do
        expect(removal).to eq(stored)
      end
    end

    context "when the playlist was unfollowed since" do
      before { playlist.update!(unfollowed_at: Time.current) }

      it "still answers the stored removal" do
        expect(removal).to eq(stored)
      end
    end
  end

  context "with a client_id given as a list naming a stored one" do
    let(:client_id) { [ "c0a8f2de-41d7-4b8f-a5b2-5f1f7a3f0c11" ] }

    before { create(:music_removal, user:, music_track: track, client_id: client_id.first) }

    it "is refused as invalid" do
      expect(invalid_errors).to eq(client_id: [ "invalid" ])
    end
  end

  context "with a client_id of another user" do
    before { create(:music_removal, client_id:) }

    it "creates the user's own removal" do
      expect([ call.created, removal.user ]).to eq([ true, user ])
    end
  end

  context "when the same client_id is inserted meanwhile" do
    let!(:stored) { create(:music_removal, user:, music_track: track, client_id:) }

    before do
      relation = user.music_removals
      allow(user).to receive(:music_removals).and_return(relation)
      allow(relation).to receive(:find_by).and_return(nil, stored)
    end

    it "answers the stored removal" do
      expect([ call.created, removal ]).to eq([ false, stored ])
    end
  end

  describe "invalid requests" do
    context "without a client_id" do
      let(:client_id) { nil }

      it "names it blank" do
        expect(invalid_errors).to eq(client_id: [ "blank" ])
      end
    end

    context "with an empty client_id" do
      let(:client_id) { "" }

      it "names it blank" do
        expect(invalid_errors).to eq(client_id: [ "blank" ])
      end
    end

    context "with a client_id longer than 64 characters" do
      let(:client_id) { "x" * 65 }

      it "names it too long" do
        expect(invalid_errors).to eq(client_id: [ "too_long" ])
      end
    end

    context "with a client_id of 64 characters" do
      let(:client_id) { "x" * 64 }

      it "accepts it" do
        expect(removal.client_id).to eq(client_id)
      end
    end

    context "with a client_id that is not a string" do
      let(:client_id) { 42 }

      it "names it invalid" do
        expect(invalid_errors).to eq(client_id: [ "invalid" ])
      end
    end

    context "without a key" do
      let(:key) { nil }

      it "names it blank" do
        expect(invalid_errors).to eq(key: [ "blank" ])
      end
    end

    context "with a malformed key" do
      let(:key) { "youtube:a b" }

      it "names it invalid" do
        expect(invalid_errors).to eq(key: [ "invalid" ])
      end
    end

    context "with a key that is not a string" do
      let(:key) { [ "youtube:oHg5SJYRHA0" ] }

      it "names it invalid" do
        expect(invalid_errors).to eq(key: [ "invalid" ])
      end
    end

    context "with both wrong" do
      let(:client_id) { "" }
      let(:key) { "" }

      it "names both" do
        expect(invalid_errors).to eq(client_id: [ "blank" ], key: [ "blank" ])
      end
    end

    context "with a wrong request" do
      let(:key) { "" }

      it "creates nothing" do
        expect { invalid_errors }.not_to change(MusicRemoval, :count)
      end
    end
  end

  describe "unknown tracks" do
    def unknown_key
      call
    rescue described_class::UnknownTrack => e
      e.key
    end

    context "with a key that is not a track" do
      let(:key) { "youtube:dQw4w9WgXcQ" }

      it "names the key" do
        expect(unknown_key).to eq("youtube:dQw4w9WgXcQ")
      end
    end

    context "with a track of an unfollowed playlist" do
      before { playlist.update!(unfollowed_at: Time.current) }

      it "is unknown" do
        expect(unknown_key).to eq(key)
      end
    end

    context "with a track of another user" do
      let(:key) { create(:music_track).key }

      it "is unknown" do
        expect(unknown_key).to eq(key)
      end
    end

    context "with an unknown track" do
      let(:key) { "youtube:dQw4w9WgXcQ" }

      it "creates nothing" do
        expect { unknown_key }.not_to change(MusicRemoval, :count)
      end
    end
  end

  context "when the track's service cannot remove" do
    before do
      allow(Music::Connector::Youtube).to receive(:capabilities)
        .and_return(Music::Connector::Capabilities.new(remove: false, isrc: false, duration: true))
    end

    it "refuses naming the service" do
      expect { call }.to raise_error(described_class::NotSupported) { |error| expect(error.service).to eq("youtube") }
    end

    it "creates nothing" do
      expect { call }.to raise_error(described_class::NotSupported) { expect(MusicRemoval.count).to eq(0) }
    end
  end
end
