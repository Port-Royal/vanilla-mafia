require "rails_helper"

RSpec.describe Music::RemoveTrackService do
  subject(:call) { described_class.call(removal) }

  let_it_be(:user) { create(:user, :judge) }
  let_it_be(:source) { create(:music_source, user:) }
  let_it_be(:playlist) { create(:music_playlist, music_source: source, external_id: "PLfollowed") }
  let_it_be(:track) { create(:music_track, music_playlist: playlist, item_ids: %w[item-1 item-2]) }

  let!(:removal) { create(:music_removal, user:, music_track: track, next_attempt_at: Time.current, attempts:) }
  let(:attempts) { 0 }
  let(:connector) { instance_double(Music::Connector::Youtube) }
  let(:result) { Music::Connector::RemoveResult.new(outcome: :removed, removed_item_ids: %w[item-1 item-2]) }
  let(:changes) { MusicChange.order(:id).map { [ it.user_id, it.music_playlist_id, it.music_track_id, it.kind, it.cause ] } }

  before do
    allow(Music::Connector).to receive(:for).and_return(connector)
    allow(connector).to receive(:remove).and_return(result)
    allow(Music::Notifications).to receive(:removal_failed)
  end

  def failing_with(error)
    allow(connector).to receive(:remove).and_raise(error)
  end

  describe "BACKOFF" do
    it "waits 1 min, 5 min, 30 min, 2 h, 6 h" do
      expect(described_class::BACKOFF).to eq([ 1.minute, 5.minutes, 30.minutes, 2.hours, 6.hours ])
    end
  end

  context "when the connector removes the track" do
    it "uses the connector of the track's source" do
      call
      expect(Music::Connector).to have_received(:for).with(source)
    end

    it "asks the connector with the playlist id and the track" do
      call
      expect(connector).to have_received(:remove).with("PLfollowed", track)
    end

    it "marks the track gone without item ids" do
      call
      expect(track.reload).to have_attributes(state: "gone", item_ids: [])
    end

    it "records a gone change caused by the removal" do
      call
      expect(changes).to eq([ [ user.id, playlist.id, track.id, "gone", "removal" ] ])
    end

    it "ends the removal done as removed" do
      freeze_time do
        call
        expect(removal.reload).to have_attributes(status: "done", outcome: "removed", completed_at: Time.current, next_attempt_at: nil)
      end
    end
  end

  context "when the service no longer has the track" do
    let(:result) { Music::Connector::RemoveResult.new(outcome: :already_gone, removed_item_ids: []) }

    it "ends the removal done as already gone" do
      call
      expect(removal.reload).to have_attributes(status: "done", outcome: "already_gone")
    end

    it "still records the track gone by the removal" do
      call
      expect(changes).to eq([ [ user.id, playlist.id, track.id, "gone", "removal" ] ])
    end
  end

  context "when the track is already gone" do
    before { track.update!(state: :gone, item_ids: []) }

    it "ends the removal as already gone" do
      call
      expect(removal.reload).to have_attributes(status: "done", outcome: "already_gone")
    end

    it "calls no connector" do
      call
      expect(Music::Connector).not_to have_received(:for)
    end

    it "records no change" do
      expect { call }.not_to change(MusicChange, :count)
    end
  end

  context "when the source needs a reconnect" do
    before { source.update!(state: :needs_reconnect) }

    it "waits for the reconnect" do
      call
      expect(removal.reload).to have_attributes(status: "pending", next_attempt_at: nil, attempts: 0)
    end

    it "calls no connector" do
      call
      expect(Music::Connector).not_to have_received(:for)
    end
  end

  context "when recording the result fails" do
    before { allow(MusicChange).to receive(:create!).and_raise(ActiveRecord::RecordInvalid) }

    it "keeps the track and the removal as they were" do
      expect { call }.to raise_error(ActiveRecord::RecordInvalid) do
        expect([ track.reload.state, removal.reload.status ]).to eq(%w[present pending])
      end
    end
  end

  context "when the grant is revoked" do
    before { failing_with(Music::Connector::Revoked.new("invalid_grant")) }

    it "marks the source as needing a reconnect" do
      call
      expect(source.reload).to have_attributes(state: "needs_reconnect", last_error: "revoked")
    end

    it "keeps the removal pending until the reconnect, without counting an attempt" do
      call
      expect(removal.reload).to have_attributes(status: "pending", next_attempt_at: nil, attempts: 0)
    end
  end

  context "when the daily quota is used up" do
    let(:reset) { 5.hours.from_now.round }

    before { failing_with(Music::Connector::QuotaExceeded.new("quota", retry_at: reset)) }

    it "tries again after the reset, without counting an attempt" do
      call
      expect(removal.reload).to have_attributes(status: "pending", next_attempt_at: reset, attempts: 0)
    end
  end

  context "when the service limits the rate" do
    before { failing_with(Music::Connector::RateLimited.new("slow down", retry_after: 90)) }

    it "tries again after the wait, without counting an attempt" do
      freeze_time do
        call
        expect(removal.reload).to have_attributes(status: "pending", next_attempt_at: 90.seconds.from_now, attempts: 0)
      end
    end
  end

  context "when the call fails for a while" do
    before { failing_with(Music::Connector::Transient.new("timeout")) }

    it "counts the attempt and tries again in a minute" do
      freeze_time do
        call
        expect(removal.reload).to have_attributes(status: "pending", attempts: 1, next_attempt_at: 1.minute.from_now)
      end
    end

    it "records nothing" do
      expect { call }.not_to(change { [ MusicChange.count, track.reload.state ] })
    end

    it "tells nobody yet" do
      call
      expect(Music::Notifications).not_to have_received(:removal_failed)
    end

    context "with four failed attempts before" do
      let(:attempts) { 4 }

      it "waits six hours" do
        freeze_time do
          call
          expect(removal.reload).to have_attributes(status: "pending", attempts: 5, next_attempt_at: 6.hours.from_now)
        end
      end
    end

    context "with five failed attempts before" do
      let(:attempts) { 5 }

      it "gives up with the error code" do
        freeze_time do
          call
          expect(removal.reload).to have_attributes(status: "failed", outcome: "transient", attempts: 6,
                                                    completed_at: Time.current, next_attempt_at: nil)
        end
      end

      it "tells the user to remove the track by hand" do
        call
        expect(Music::Notifications).to have_received(:removal_failed).with(removal).once
      end
    end
  end

  context "when the transient error carries its own code" do
    let(:attempts) { 5 }

    before { failing_with(Music::Connector::Transient.new("loop", code: "incomplete_read")) }

    it "fails with that code" do
      call
      expect(removal.reload.outcome).to eq("incomplete_read")
    end
  end

  {
    Music::Connector::PlaylistNotFound => "playlist_not_found",
    Music::Connector::Forbidden => "forbidden",
    Music::Connector::Unsupported => "unsupported"
  }.each do |error_class, code|
    context "when the connector raises #{error_class.name.demodulize}" do
      before { failing_with(error_class.new("no")) }

      it "fails at once with the error code" do
        freeze_time do
          call
          expect(removal.reload).to have_attributes(status: "failed", outcome: code, attempts: 0, completed_at: Time.current, next_attempt_at: nil)
        end
      end

      it "records nothing" do
        expect { call }.not_to(change { [ MusicChange.count, track.reload.state ] })
      end

      it "tells the user to remove the track by hand" do
        call
        expect(Music::Notifications).to have_received(:removal_failed).with(removal).once
      end
    end
  end
end
