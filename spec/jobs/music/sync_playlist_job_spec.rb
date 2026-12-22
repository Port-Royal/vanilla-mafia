require "rails_helper"

RSpec.describe Music::SyncPlaylistJob do
  subject(:perform) { described_class.perform_now(playlist) }

  let_it_be(:judge) { create(:user, :judge) }
  let_it_be(:source) { create(:music_source, user: judge) }
  let!(:playlist) { create(:music_playlist, music_source: source) }
  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }
  let(:connector) { instance_double(Music::Connector::Youtube) }
  let(:items) { [] }
  let(:changes) { MusicChange.order(:id).map { [ _1.music_track.key, _1.kind, _1.cause ] } }

  before do
    allow(Music::Connector).to receive(:for).and_return(connector)
    allow(connector).to receive(:read_playlist) do
      Music::Connector::Snapshot.new(external_id: playlist.external_id, title: "Мафия", items:, read_at: Time.current)
    end
  end

  def item(id)
    Music::Connector::Item.new(key: "youtube:#{id}", external_id: id, item_ids: [ "item-#{id}" ], artist: "Artist",
                               title: "Title", duration_ms: 100_000, isrc: nil, playable: true)
  end

  def track(id, state: "present")
    create(:music_track, music_playlist: playlist, external_id: id, state:, item_ids: state == "gone" ? [] : [ "item-#{id}" ])
  end

  describe "concurrency" do
    it "runs one job per playlist at a time" do
      expect(described_class.concurrency_limit).to eq(1)
    end

    it "shares the MusicPlaylist group with the removal of the same playlist" do
      expect(described_class.concurrency_group).to eq("MusicPlaylist")
    end

    # The lock is held through the network read; a removal that ran inside a diff would be undone by it.
    it "holds the lock for 15 minutes, above the longest read" do
      expect(described_class.concurrency_duration).to eq(15.minutes)
    end

    it "keys the lock on the playlist" do
      expect(described_class.new(playlist).concurrency_key).to eq("MusicPlaylist/MusicPlaylist/#{playlist.id}")
    end
  end

  context "when a track is added" do
    let(:items) { [ item("aaaaaaaaaaa") ] }

    it "records it" do
      perform
      expect(changes).to eq([ %w[youtube:aaaaaaaaaaa added playlist] ])
    end

    it "notifies the user of the run's changes" do
      allow(Music::Notifications).to receive(:changes)
      perform
      expect(Music::Notifications).to have_received(:changes).with(playlist, MusicChange.order(:id).to_a)
    end
  end

  context "when a track is removed" do
    before { track("aaaaaaaaaaa") }

    it "records it gone" do
      perform
      expect(changes).to eq([ %w[youtube:aaaaaaaaaaa gone playlist] ])
    end
  end

  context "when a gone track is added again" do
    let(:items) { [ item("aaaaaaaaaaa") ] }

    before { track("aaaaaaaaaaa", state: "gone") }

    it "records it added" do
      perform
      expect(changes).to eq([ %w[youtube:aaaaaaaaaaa added playlist] ])
    end
  end

  context "when the playlist is unchanged" do
    let(:items) { [ item("aaaaaaaaaaa") ] }

    before { track("aaaaaaaaaaa") }

    it "records nothing" do
      expect { perform }.not_to change(MusicChange, :count)
    end

    it "notifies nobody" do
      allow(Music::Notifications).to receive(:changes)
      perform
      expect(Music::Notifications).not_to have_received(:changes)
    end

    it "marks the playlist synced" do
      freeze_time do
        perform
        expect(playlist.reload.last_synced_at).to eq(Time.current)
      end
    end
  end

  context "when the connector fails" do
    before do
      track("aaaaaaaaaaa")
      allow(connector).to receive(:read_playlist).and_raise(Music::Connector::Transient.new("timeout"))
    end

    it "records nothing" do
      expect { perform }.not_to(change { [ MusicChange.count, MusicTrack.pluck(:state) ] })
    end

    it "stores the failure on the playlist" do
      perform
      expect(playlist.reload.last_read_error).to eq("transient")
    end
  end

  context "when the grant is revoked" do
    before { allow(connector).to receive(:read_playlist).and_raise(Music::Connector::Revoked.new("invalid_grant")) }

    it "marks the source as needing a reconnect" do
      perform
      expect(source.reload.state).to eq("needs_reconnect")
    end
  end

  shared_examples "a skipped sync" do
    it "does not read the playlist" do
      perform
      expect(Music::Connector).not_to have_received(:for)
    end
  end

  context "when the music_sync toggle is off" do
    before { toggle.update!(enabled: false) }

    it_behaves_like "a skipped sync"
  end

  context "when the user lost the judge grant" do
    before { judge.user_grants.destroy_all }

    it_behaves_like "a skipped sync"
  end

  context "when the playlist was unfollowed since the job was enqueued" do
    before { playlist.update!(unfollowed_at: Time.current) }

    it_behaves_like "a skipped sync"
  end

  context "when the source needs a reconnect" do
    before { source.update!(state: :needs_reconnect) }

    it_behaves_like "a skipped sync"
  end

  context "when the source was disconnected after the job was enqueued" do
    include ActiveJob::TestHelper

    before do
      described_class.perform_later(playlist)
      source.destroy!
    end

    it "drops the job" do
      expect { perform_enqueued_jobs }.not_to raise_error
    end
  end
end
