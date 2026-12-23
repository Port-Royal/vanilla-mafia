require "rails_helper"

RSpec.describe Music::Notifications do
  include ActiveJob::TestHelper

  let_it_be(:user) { create(:user) }
  let_it_be(:source) { create(:music_source, user:) }
  let_it_be(:playlist) { create(:music_playlist, music_source: source, title: "Мафия — вечер") }

  def change(kind)
    create(:music_change, music_track: create(:music_track, music_playlist: playlist), kind:)
  end

  describe ".changes" do
    subject(:notify) { described_class.changes(playlist, changes) }

    let(:changes) { [ change("added"), change("added"), change("gone") ] }

    it "pushes the counts and the last cursor of the run, and says the same in the DM" do
      expect { notify }.to have_enqueued_job(Music::NotifyJob).with(
        user,
        { "data" => { "type" => "music_changes", "cursor" => changes.last.id.to_s, "added" => "2", "gone" => "1" },
          "android" => { "priority" => "high", "collapse_key" => "music_changes", "ttl" => "86400s" },
          "text" => "В плейлисте «Мафия — вечер»: 2 новых трека, 1 удалён" },
        device_ids: nil
      )
    end

    context "with additions only" do
      let(:changes) { Array.new(5) { change("added") } }

      it "names only them" do
        notify
        expect(enqueued_jobs.last["arguments"][1]["text"]).to eq("В плейлисте «Мафия — вечер»: 5 новых треков")
      end
    end

    context "with one addition" do
      let(:changes) { [ change("added") ] }

      it "counts it" do
        notify
        expect(enqueued_jobs.last["arguments"][1]["data"]).to include("added" => "1", "gone" => "0")
      end
    end

    context "with removals only" do
      let(:changes) { [ change("gone"), change("gone") ] }

      it "names only them" do
        notify
        expect(enqueued_jobs.last["arguments"][1]["text"]).to eq("В плейлисте «Мафия — вечер»: 2 удалено")
      end
    end
  end

  describe ".missing" do
    subject(:notify) { described_class.missing(device, 3) }

    let_it_be(:device) { create(:music_device, api_token: create(:api_token, user:)) }

    it "pushes the count to that device only" do
      expect { notify }.to have_enqueued_job(Music::NotifyJob).with(
        user,
        { "data" => { "type" => "music_missing", "count" => "3" },
          "android" => { "priority" => "normal", "collapse_key" => "music_missing", "ttl" => "86400s" },
          "text" => "Ждут загрузки: 3 трека" },
        device_ids: [ device.id ]
      )
    end
  end

  describe ".needs_reconnect" do
    subject(:notify) { described_class.needs_reconnect(source) }

    it "pushes the source state for a week" do
      expect { notify }.to have_enqueued_job(Music::NotifyJob).with(
        user,
        { "data" => { "type" => "music_source", "service" => "youtube", "state" => "needs_reconnect" },
          "android" => { "priority" => "normal", "collapse_key" => "music_source", "ttl" => "604800s" },
          "text" => "YouTube отключился: переподключите на сайте" },
        device_ids: nil
      )
    end
  end

  describe ".sync_failing" do
    subject(:notify) { described_class.sync_failing(playlist) }

    before { playlist.update!(last_read_error: "incomplete_read") }

    it "pushes the service and the last error for a week" do
      expect { notify }.to have_enqueued_job(Music::NotifyJob).with(
        user,
        { "data" => { "type" => "music_sync_failing", "service" => "youtube", "error" => "incomplete_read" },
          "android" => { "priority" => "normal", "collapse_key" => "music_sync_failing", "ttl" => "604800s" },
          "text" => "Плейлист «Мафия — вечер» не обновляется сутки" },
        device_ids: nil
      )
    end
  end

  describe "a user who reads English" do
    let_it_be(:reader) { create(:user, locale: "en") }
    let_it_be(:english_playlist) { create(:music_playlist, music_source: create(:music_source, user: reader), title: "Night") }
    let_it_be(:device) { create(:music_device, api_token: create(:api_token, user: reader)) }

    let(:text) { enqueued_jobs.last["arguments"][1]["text"] }

    it "gets the change DM in English" do
      described_class.changes(english_playlist, [ create(:music_change, music_track: create(:music_track, music_playlist: english_playlist)) ])
      expect(text).to eq("Playlist “Night”: 1 new track")
    end

    it "gets the reminder in English" do
      described_class.missing(device, 3)
      expect(text).to eq("Waiting for download: 3 tracks")
    end

    it "leaves the locale of the caller" do
      described_class.missing(device, 3)
      expect(I18n.locale).to eq(:ru)
    end
  end

  describe ".removal_failed" do
    subject(:notify) { described_class.removal_failed(removal) }

    let_it_be(:track) { create(:music_track, music_playlist: playlist, artist: "Rick Astley", title: "Never Gonna Give You Up") }
    let_it_be(:removal) { create(:music_removal, music_track: track, user:) }

    it "sends only a DM naming the track" do
      expect { notify }.to have_enqueued_job(Music::NotifyJob).with(
        user, { "text" => "Не удалось убрать из плейлиста «Rick Astley — Never Gonna Give You Up»: удалите вручную" }, device_ids: nil
      )
    end
  end
end
