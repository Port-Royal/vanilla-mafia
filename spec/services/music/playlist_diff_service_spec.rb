require "rails_helper"

RSpec.describe Music::PlaylistDiffService do
  subject(:call) { described_class.call(playlist) }

  let_it_be(:user) { create(:user) }
  let_it_be(:source) { create(:music_source, user:) }
  let!(:playlist) { create(:music_playlist, music_source: source, title: "Старое название") }
  let(:connector) { instance_double(Music::Connector::Youtube) }
  let(:items) { [] }
  let(:snapshot) do
    Music::Connector::Snapshot.new(external_id: playlist.external_id, title: "Мафия — вечер", items:, read_at: Time.current)
  end
  let(:changes) { MusicChange.order(:id).map { [ _1.music_track.key, _1.kind, _1.cause ] } }
  let(:tracks) { playlist.music_tracks.order(:id) }

  before do
    allow(Music::Connector).to receive(:for).and_return(connector)
    allow(connector).to receive(:read_playlist).and_return(snapshot)
  end

  def item(id, playable: true, **attributes)
    Music::Connector::Item.new(key: "youtube:#{id}", external_id: id, item_ids: [ "item-#{id}" ], artist: "Artist #{id}",
                               title: "Title #{id}", duration_ms: 100_000, isrc: nil, playable:, **attributes)
  end

  def track(id, **attributes)
    create(:music_track, music_playlist: playlist, external_id: id, item_ids: [ "item-#{id}" ], **attributes)
  end

  describe "reading" do
    let!(:with_duration) { track("timed000001", duration_ms: 1) }
    # A live stream's duration reads as zero.
    let!(:live_stream) { track("live0000001", duration_ms: 0) }
    let!(:without_duration) { track("untimed0001", duration_ms: nil) }

    before { call }

    it "reads the playlist through the source's connector" do
      expect(Music::Connector).to have_received(:for).with(source)
    end

    it "passes the playlist id and the external ids whose duration is stored" do
      expect(connector).to have_received(:read_playlist).with(playlist.external_id, known_durations: Set[with_duration.external_id, live_stream.external_id])
    end
  end

  describe "the first read of a playlist" do
    let(:items) do
      [ item("aaaaaaaaaaa", item_ids: %w[i1 i2], artist: "Rick Astley", title: "Never Gonna", duration_ms: 213_000, isrc: "USRC17607839"),
        item("ppppppppppp", playable: false),
        item("bbbbbbbbbbb") ]
    end

    it "stores every playable track" do
      freeze_time do
        call
        expect(tracks.first).to have_attributes(key: "youtube:aaaaaaaaaaa", external_id: "aaaaaaaaaaa", item_ids: %w[i1 i2],
                                                artist: "Rick Astley", title: "Never Gonna", duration_ms: 213_000,
                                                isrc: "USRC17607839", state: "present", first_seen_at: Time.current)
      end
    end

    it "stores the tracks in playlist order and skips the ones that cannot be played" do
      call
      expect(tracks.map(&:key)).to eq(%w[youtube:aaaaaaaaaaa youtube:bbbbbbbbbbb])
    end

    it "records an added change per track, in playlist order" do
      call
      expect(changes).to eq([ %w[youtube:aaaaaaaaaaa added playlist], %w[youtube:bbbbbbbbbbb added playlist] ])
    end

    it "records the changes for the playlist's user" do
      call
      expect(MusicChange.all).to all(have_attributes(user_id: user.id, music_playlist_id: playlist.id))
    end

    it "returns the recorded changes" do
      expect(call).to eq(MusicChange.order(:id).to_a)
    end
  end

  describe "an unchanged playlist" do
    let!(:stored) { track("aaaaaaaaaaa", duration_ms: 213_000, isrc: "USRC17607839", first_seen_at: 1.day.ago) }
    let(:items) { [ item("aaaaaaaaaaa", item_ids: %w[i1 i9], artist: "New artist", title: "New title", duration_ms: nil, isrc: nil) ] }

    it "records no change" do
      expect { call }.not_to change(MusicChange, :count)
    end

    it "returns no change" do
      expect(call).to eq([])
    end

    it "refreshes the metadata but keeps the stored duration and ISRC" do
      call
      expect(stored.reload).to have_attributes(item_ids: %w[i1 i9], artist: "New artist", title: "New title",
                                               duration_ms: 213_000, isrc: "USRC17607839", state: "present")
    end

    it "keeps first_seen_at" do
      expect { call }.not_to(change { stored.reload.first_seen_at })
    end

    context "when the read carries a duration and an ISRC" do
      let(:items) { [ item("aaaaaaaaaaa", duration_ms: 200_000, isrc: "GBAYE0601498") ] }

      it "stores them" do
        call
        expect(stored.reload).to have_attributes(duration_ms: 200_000, isrc: "GBAYE0601498")
      end
    end
  end

  describe "a track gone from the playlist" do
    let!(:present) { track("ppppppppppp") }
    let!(:unavailable) { track("uuuuuuuuuuu", state: "unavailable") }
    let!(:already_gone) { track("ggggggggggg", state: "gone", item_ids: []) }
    let!(:kept) { track("kkkkkkkkkkk") }
    let(:items) { [ item("kkkkkkkkkkk") ] }

    it "marks the missing present and unavailable tracks gone, without item ids" do
      call
      expect([ present, unavailable ].map(&:reload)).to all(have_attributes(state: "gone", item_ids: []))
    end

    it "records a gone change per newly gone track, in stored order" do
      call
      expect(changes).to eq([ %w[youtube:ppppppppppp gone playlist], %w[youtube:uuuuuuuuuuu gone playlist] ])
    end

    it "leaves the track still in the playlist present" do
      call
      expect(kept.reload.state).to eq("present")
    end

    context "with a pending removal of the track" do
      let!(:removal) { create(:music_removal, music_track: present) }

      it "records the gone change as caused by the removal" do
        call
        expect(changes.first).to eq(%w[youtube:ppppppppppp gone removal])
      end

      it "finishes the removal" do
        freeze_time do
          call
          expect(removal.reload).to have_attributes(status: "done", outcome: "removed", completed_at: Time.current)
        end
      end
    end

    context "with a pending removal of an unavailable track" do
      let!(:removal) { create(:music_removal, music_track: unavailable) }

      it "records the gone change as caused by the removal" do
        call
        expect(changes.second).to eq(%w[youtube:uuuuuuuuuuu gone removal])
      end

      it "finishes the removal" do
        call
        expect(removal.reload).to have_attributes(status: "done", outcome: "removed")
      end
    end

    context "with a finished removal of the track" do
      before { create(:music_removal, music_track: present, status: "failed", outcome: "forbidden") }

      it "records the gone change as seen in the playlist" do
        call
        expect(changes.first).to eq(%w[youtube:ppppppppppp gone playlist])
      end
    end
  end

  describe "a track added again" do
    let!(:gone) { track("aaaaaaaaaaa", state: "gone", item_ids: [], first_seen_at: 1.week.ago) }
    let(:items) { [ item("aaaaaaaaaaa", item_ids: %w[i5]) ] }

    it "makes it present with its new item ids" do
      call
      expect(gone.reload).to have_attributes(state: "present", item_ids: %w[i5])
    end

    it "records an added change" do
      call
      expect(changes).to eq([ %w[youtube:aaaaaaaaaaa added playlist] ])
    end

    it "keeps first_seen_at" do
      expect { call }.not_to(change { gone.reload.first_seen_at })
    end

    context "when it cannot be played" do
      let(:items) { [ item("aaaaaaaaaaa", item_ids: %w[i5], playable: false) ] }

      it "leaves it gone without a change" do
        call
        expect([ gone.reload.state, gone.item_ids, changes ]).to eq([ "gone", [], [] ])
      end
    end
  end

  describe "a track that cannot be played any more" do
    let!(:stored) { track("aaaaaaaaaaa", artist: "Rick Astley", title: "Never Gonna") }
    let(:items) { [ item("aaaaaaaaaaa", item_ids: %w[i7], artist: nil, title: "Private video", playable: false) ] }

    it "becomes unavailable with its new item ids and its known artist and title" do
      call
      expect(stored.reload).to have_attributes(state: "unavailable", item_ids: %w[i7], artist: "Rick Astley", title: "Never Gonna")
    end

    it "records no change" do
      expect { call }.not_to change(MusicChange, :count)
    end

    context "when it can be played again" do
      let!(:stored) { track("aaaaaaaaaaa", state: "unavailable") }
      let(:items) { [ item("aaaaaaaaaaa", title: "Back") ] }

      it "becomes present with the read metadata, without a change" do
        call
        expect([ stored.reload.state, stored.title, changes ]).to eq([ "present", "Back", [] ])
      end
    end
  end

  describe "the order of the changes of one run" do
    let!(:first_stored) { track("sssssssss01", first_seen_at: 2.days.ago) }
    let!(:second_stored) { track("sssssssss02", first_seen_at: 1.day.ago) }
    let(:items) { [ item("nnnnnnnnn02"), item("nnnnnnnnn01") ] }

    before { first_stored.update_column(:first_seen_at, 1.hour.ago) }

    it "puts the added tracks in playlist order, then the gone ones in stored order" do
      call
      expect(changes).to eq([ %w[youtube:nnnnnnnnn02 added playlist], %w[youtube:nnnnnnnnn01 added playlist],
                              %w[youtube:sssssssss02 gone playlist], %w[youtube:sssssssss01 gone playlist] ])
    end

    it "returns the changes in that order" do
      expect(call).to eq(MusicChange.order(:id).to_a)
    end
  end

  describe "another playlist's track with the same key" do
    let!(:other) { create(:music_track, external_id: "aaaaaaaaaaa", key: "youtube:aaaaaaaaaaa") }
    let(:items) { [ item("aaaaaaaaaaa", title: "Mine") ] }

    it "is left alone" do
      call
      expect(other.reload.title).not_to eq("Mine")
    end

    it "does not hide the key from this playlist" do
      call
      expect(changes).to eq([ %w[youtube:aaaaaaaaaaa added playlist] ])
    end
  end

  describe "a read that cannot be stored" do
    let!(:stored) { track("sssssssssss") }

    context "with a new track without a title" do
      let(:items) { [ item("aaaaaaaaaaa"), item("bbbbbbbbbbb", title: "") ] }

      it "raises" do
        expect { call }.to raise_error(ActiveRecord::RecordInvalid)
      end

      it "keeps nothing of the run" do
        expect { suppress(ActiveRecord::RecordInvalid) { call } }.not_to(change { [ MusicTrack.count, MusicChange.count ] })
      end
    end

    context "with a stored track losing its title" do
      let(:items) { [ item("sssssssssss", title: "") ] }

      it "raises" do
        expect { call }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context "with a playlist without a title" do
      let(:snapshot) { Music::Connector::Snapshot.new(external_id: playlist.external_id, title: "", items: [], read_at: Time.current) }

      it "raises" do
        expect { call }.to raise_error(ActiveRecord::RecordInvalid)
      end

      it "leaves the stored tracks as they were" do
        expect { suppress(ActiveRecord::RecordInvalid) { call } }.not_to(change { stored.reload.state })
      end
    end
  end

  describe "a playlist that stops being followed during the read" do
    let!(:stored) { track("sssssssssss") }
    let!(:other_followed) { create(:music_playlist) }
    let(:items) { [ item("aaaaaaaaaaa") ] }

    before do
      allow(connector).to receive(:read_playlist) do
        side_effect.call
        snapshot
      end
    end

    context "when it is unfollowed" do
      let(:side_effect) { -> { MusicPlaylist.where(id: playlist.id).update_all(unfollowed_at: Time.current) } }

      it "records nothing" do
        expect { call }.not_to(change { [ MusicChange.count, MusicTrack.count, stored.reload.state ] })
      end

      it "returns no change" do
        expect(call).to eq([])
      end

      it "does not mark the playlist synced" do
        expect { call }.not_to(change { playlist.reload.last_synced_at })
      end
    end

    context "when its source no longer is active" do
      let(:side_effect) { -> { MusicSource.where(id: source.id).update_all(state: "needs_reconnect") } }

      it "records nothing" do
        expect { call }.not_to(change { [ MusicChange.count, MusicTrack.count, stored.reload.state ] })
      end
    end

    context "when the source is disconnected" do
      let(:side_effect) { -> { MusicSource.where(id: source.id).delete_all } }

      it "returns no change" do
        expect(call).to eq([])
      end
    end
  end

  describe "a successful read" do
    before do
      playlist.update!(state: "missing", last_read_failed_at: 1.hour.ago, last_read_error: "transient",
                       stale_notified_at: 1.hour.ago, last_synced_at: 2.days.ago)
    end

    it "stores the title and the sync time, and clears the failure" do
      freeze_time do
        call
        expect(playlist.reload).to have_attributes(title: "Мафия — вечер", last_synced_at: Time.current, state: "ok",
                                                   last_read_failed_at: nil, last_read_error: nil, stale_notified_at: nil)
      end
    end
  end

  describe "a failed read" do
    let!(:stored) { track("aaaaaaaaaaa") }
    let(:error) { Music::Connector::Transient.new("page token seen twice", code: "incomplete_read") }

    let(:synced_at) { Time.zone.parse("2026-12-20 10:00:00") }

    before do
      playlist.update!(last_synced_at: synced_at)
      allow(connector).to receive(:read_playlist).and_raise(error)
    end

    it "records nothing" do
      expect { call }.not_to(change { [ MusicChange.count, stored.reload.attributes ] })
    end

    it "returns no change" do
      expect(call).to eq([])
    end

    it "stores the failure and keeps the last sync time" do
      freeze_time do
        call
        expect(playlist.reload).to have_attributes(last_read_failed_at: Time.current, last_read_error: "incomplete_read",
                                                   last_synced_at: synced_at, state: "ok", title: "Старое название")
      end
    end

    it "keeps the source active" do
      call
      expect(source.reload.state).to eq("active")
    end

    context "when the grant is revoked" do
      let(:error) { Music::Connector::Revoked.new("refresh refused") }

      it "marks the source as needing a reconnect" do
        call
        expect(source.reload).to have_attributes(state: "needs_reconnect", last_error: "revoked")
      end

      it "stores the failure" do
        call
        expect(playlist.reload.last_read_error).to eq("revoked")
      end
    end

    context "when the playlist is not found" do
      let(:error) { Music::Connector::PlaylistNotFound.new("gone") }

      it "marks the playlist missing" do
        call
        expect(playlist.reload).to have_attributes(state: "missing", last_read_error: "playlist_not_found")
      end

      it "keeps the source active" do
        call
        expect(source.reload.state).to eq("active")
      end
    end

    context "when the quota is used up" do
      let(:error) { Music::Connector::QuotaExceeded.new("quota", retry_at: 1.day.from_now) }

      it "stores only the failure" do
        call
        expect([ playlist.reload.state, playlist.last_read_error, source.reload.state ]).to eq(%w[ok quota_exceeded active])
      end
    end

    context "when the error is not a connector error" do
      before { allow(connector).to receive(:read_playlist).and_raise(ArgumentError, "bug") }

      it "raises it" do
        expect { call }.to raise_error(ArgumentError, "bug")
      end
    end
  end

  describe "reads failing for a day" do
    let(:error) { Music::Connector::Transient.new("page token seen twice", code: "incomplete_read") }
    let(:followed_at) { 1.week.ago }
    let(:last_synced_at) { 24.hours.ago }
    let(:stale_notified_at) { nil }

    around { |example| freeze_time { example.run } }

    before do
      allow(Music::Notifications).to receive(:sync_failing)
      playlist.update!(followed_at:, last_synced_at:, stale_notified_at:)
      allow(connector).to receive(:read_playlist).and_raise(error)
      call
    end

    shared_examples "a notice" do
      it "tells the user once" do
        expect(Music::Notifications).to have_received(:sync_failing).with(playlist).once
      end

      it "marks the playlist notified" do
        expect(playlist.reload.stale_notified_at).to eq(Time.current)
      end
    end

    shared_examples "no notice" do
      it "tells nobody" do
        expect(Music::Notifications).not_to have_received(:sync_failing)
      end
    end

    context "with the last sync 24 hours ago" do
      it_behaves_like "a notice"

      it "stores the failure before telling" do
        expect(playlist.reload.last_read_error).to eq("incomplete_read")
      end
    end

    context "with the last sync less than 24 hours ago" do
      let(:last_synced_at) { 24.hours.ago + 1.second }

      it_behaves_like "no notice"

      it "leaves the playlist unmarked" do
        expect(playlist.reload.stale_notified_at).to be_nil
      end
    end

    context "when told already" do
      let(:stale_notified_at) { 2.hours.ago }

      it_behaves_like "no notice"

      it "keeps the first notice time" do
        expect(playlist.reload.stale_notified_at).to eq(2.hours.ago)
      end
    end

    context "when the playlist was never synced and was followed a day ago" do
      let(:last_synced_at) { nil }
      let(:followed_at) { 24.hours.ago }

      it_behaves_like "a notice"
    end

    context "when the playlist was never synced and was followed lately" do
      let(:last_synced_at) { nil }
      let(:followed_at) { 1.hour.ago }

      it_behaves_like "no notice"
    end

    context "when the playlist was followed again lately" do
      let(:followed_at) { 1.hour.ago }
      let(:last_synced_at) { 1.month.ago }

      it_behaves_like "no notice"
    end

    context "when the playlist is not found" do
      let(:error) { Music::Connector::PlaylistNotFound.new("gone") }

      it_behaves_like "a notice"
    end

    context "when the grant is revoked" do
      let(:error) { Music::Connector::Revoked.new("refresh refused") }

      it_behaves_like "no notice"
    end
  end
end
