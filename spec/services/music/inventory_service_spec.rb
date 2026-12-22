require "rails_helper"

RSpec.describe Music::InventoryService do
  subject(:call) { described_class.call(api_token, keys) }

  let_it_be(:user) { create(:user, :judge) }
  # A token of another user first, so the token's id differs from its user's.
  let_it_be(:api_token) { create_list(:api_token, 2).then { create(:api_token, user:) } }
  let_it_be(:playlist) { create(:music_playlist, music_source: create(:music_source, user:)) }
  let_it_be(:held) { create(:music_track, music_playlist: playlist, key: "youtube:held", first_seen_at: 3.hours.ago) }
  let_it_be(:later) { create(:music_track, music_playlist: playlist, key: "youtube:later", first_seen_at: 1.hour.ago) }
  let_it_be(:earlier) { create(:music_track, music_playlist: playlist, key: "youtube:earlier", first_seen_at: 2.hours.ago) }
  let_it_be(:unavailable) { create(:music_track, :unavailable, music_playlist: playlist, key: "youtube:private") }
  let_it_be(:gone) { create(:music_track, :gone, music_playlist: playlist, key: "youtube:gone") }
  let_it_be(:unfollowed) do
    create(:music_track, music_playlist: create(:music_playlist, :unfollowed, music_source: playlist.music_source), key: "youtube:old")
  end
  let_it_be(:others) { create(:music_track, key: "youtube:others") }

  let(:keys) { [ "youtube:held", "local:7f3a91", "youtube:held" ] }
  let(:device) { api_token.reload.music_device }
  let(:stored_keys) { device.music_library_entries.pluck(:key) }

  describe "MAX_KEYS" do
    it "is 20,000" do
      expect(described_class::MAX_KEYS).to eq(20_000)
    end
  end

  it "stores the keys once each, of any service" do
    call
    expect(stored_keys).to contain_exactly("youtube:held", "local:7f3a91")
  end

  it "counts the keys stored" do
    expect(call.reported).to eq(2)
  end

  it "answers the present tracks of the followed playlists the library lacks, in stored order" do
    expect(call.missing).to eq([ earlier, later ])
  end

  it "dates the report" do
    freeze_time do
      call
      expect(device.inventory_reported_at).to eq(Time.current)
    end
  end

  context "with an empty library" do
    let(:keys) { [] }

    it "stores nothing" do
      call
      expect(stored_keys).to be_empty
    end

    it "answers every present track as missing" do
      expect(call.missing).to eq([ held, earlier, later ])
    end
  end

  context "with an earlier report" do
    let!(:existing) { create(:music_device, api_token:, inventory_reported_at: 1.day.ago) }

    before { create(:music_library_entry, music_device: existing, key: "youtube:earlier") }

    it "replaces the set" do
      call
      expect(stored_keys).to contain_exactly("youtube:held", "local:7f3a91")
    end

    it "keeps the device" do
      expect { call }.not_to change(MusicDevice, :count)
    end

    it "dates the new report" do
      freeze_time do
        call
        expect(existing.reload.inventory_reported_at).to eq(Time.current)
      end
    end
  end

  context "with another device of the user" do
    let!(:other_device) { create(:music_device, api_token: create(:api_token, user:)) }

    before { create(:music_library_entry, music_device: other_device, key: "youtube:earlier") }

    it "keeps that device's set" do
      call
      expect(other_device.music_library_entries.pluck(:key)).to eq([ "youtube:earlier" ])
    end
  end

  context "with more keys than the limit" do
    let(:keys) { Array.new(20_001) { |index| "local:#{index}" } }

    it "refuses them and stores nothing" do
      expect { call }.to raise_error(described_class::TooLarge) { expect(MusicDevice.count).to eq(0) }
    end
  end

  context "with exactly the limit" do
    let(:keys) { Array.new(20_000) { |index| "local:#{index}" } }

    it "stores them all" do
      call
      expect(device.music_library_entries.count).to eq(20_000)
    end
  end

  context "with a malformed key" do
    let(:keys) { [ "youtube:held", "youtube held", "nope" ] }

    it "names the first bad one and stores nothing" do
      expect { call }.to raise_error(described_class::Invalid) do |error|
        expect([ error.index, error.key, MusicDevice.count ]).to eq([ 1, "youtube held", 0 ])
      end
    end
  end

  context "when storing fails half way" do
    let!(:existing) { create(:music_device, api_token:) }

    before do
      create(:music_library_entry, music_device: existing, key: "youtube:earlier")
      allow(MusicLibraryEntry).to receive(:insert_all!).and_raise(ActiveRecord::StatementInvalid)
    end

    it "keeps the earlier set" do
      expect { call }.to raise_error(ActiveRecord::StatementInvalid) { expect(existing.music_library_entries.pluck(:key)).to eq([ "youtube:earlier" ]) }
    end
  end

  context "with an element that is not a string" do
    let(:keys) { [ 42 ] }

    it "refuses it" do
      expect { call }.to raise_error(described_class::Invalid) { |error| expect([ error.index, error.key ]).to eq([ 0, 42 ]) }
    end
  end

  context "with a malformed key after an earlier report" do
    let(:keys) { [ "bad" ] }
    let!(:existing) { create(:music_device, api_token:) }

    before { create(:music_library_entry, music_device: existing, key: "youtube:earlier") }

    it "keeps the earlier set" do
      expect { call }.to raise_error(described_class::Invalid) { expect(existing.music_library_entries.pluck(:key)).to eq([ "youtube:earlier" ]) }
    end
  end
end
