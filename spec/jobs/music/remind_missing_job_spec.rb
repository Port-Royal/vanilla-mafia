require "rails_helper"

RSpec.describe Music::RemindMissingJob do
  subject(:perform) { described_class.perform_now }

  let_it_be(:user) { create(:user, :judge) }
  let_it_be(:playlist) { create(:music_playlist, music_source: create(:music_source, user:)) }
  let_it_be(:held) { create(:music_track, music_playlist: playlist) }
  let_it_be(:first_missing) { create(:music_track, music_playlist: playlist) }
  let_it_be(:second_missing) { create(:music_track, music_playlist: playlist) }
  let_it_be(:unavailable) { create(:music_track, :unavailable, music_playlist: playlist) }
  let_it_be(:gone) { create(:music_track, :gone, music_playlist: playlist) }
  let_it_be(:unfollowed_track) { create(:music_track, music_playlist: create(:music_playlist, :unfollowed, music_source: playlist.music_source)) }

  let!(:toggle) { create(:feature_toggle, key: "music_sync", enabled: true) }
  let!(:device) { create(:music_device, api_token: create(:api_token, user:), inventory_reported_at: 1.day.ago, last_reminded_at:) }
  let(:last_reminded_at) { nil }

  around { |example| freeze_time { example.run } }

  before do
    create(:music_library_entry, music_device: device, key: held.key)
    allow(Music::Notifications).to receive(:missing)
  end

  context "with present tracks missing from the library" do
    before { perform }

    it "reminds the device of how many" do
      expect(Music::Notifications).to have_received(:missing).with(device, 2).once
    end

    it "stamps the reminder" do
      expect(device.reload.last_reminded_at).to eq(Time.current)
    end
  end

  shared_examples "no reminder" do
    it "reminds nobody" do
      perform
      expect(Music::Notifications).not_to have_received(:missing)
    end

    it "leaves the reminder time" do
      expect { perform }.not_to(change { device.reload.last_reminded_at })
    end
  end

  context "with every present track in the library" do
    before do
      create(:music_library_entry, music_device: device, key: first_missing.key)
      create(:music_library_entry, music_device: device, key: second_missing.key)
    end

    it_behaves_like "no reminder"
  end

  context "when reminded less than 20 hours ago" do
    let(:last_reminded_at) { 20.hours.ago + 1.second }

    it_behaves_like "no reminder"
  end

  context "when reminded 20 hours ago" do
    let(:last_reminded_at) { 20.hours.ago }

    it "reminds again" do
      perform
      expect(Music::Notifications).to have_received(:missing).with(device, 2)
    end
  end

  context "when the device never reported its library" do
    before { device.update!(inventory_reported_at: nil) }

    it_behaves_like "no reminder"
  end

  context "when the API token is revoked" do
    before { device.api_token.revoke! }

    it_behaves_like "no reminder"
  end

  context "when the music_sync toggle is off" do
    before { toggle.update!(enabled: false) }

    it_behaves_like "no reminder"
  end

  context "when the user lost the judge grant" do
    before { user.user_grants.destroy_all }

    it_behaves_like "no reminder"
  end

  context "with an earlier device of a user without access" do
    let!(:device) do
      create(:music_device, api_token: create(:api_token, user: create(:user)), inventory_reported_at: 1.day.ago)
      create(:music_device, api_token: create(:api_token, user:), inventory_reported_at: 1.day.ago)
    end

    it "still reminds the later one" do
      perform
      expect(Music::Notifications).to have_received(:missing).with(device, 2)
    end
  end

  context "with an earlier device lacking nothing" do
    let!(:device) do
      create(:music_device, api_token: create(:api_token, user: create(:user, :judge)), inventory_reported_at: 1.day.ago)
      create(:music_device, api_token: create(:api_token, user:), inventory_reported_at: 1.day.ago)
    end

    it "still reminds the later one" do
      perform
      expect(Music::Notifications).to have_received(:missing).with(device, 2)
    end
  end

  context "with a device of another user" do
    let!(:other_device) { create(:music_device, api_token: create(:api_token, user: create(:user, :judge)), inventory_reported_at: 1.day.ago) }

    it "counts only that user's tracks for it" do
      perform
      expect(Music::Notifications).not_to have_received(:missing).with(other_device, anything)
    end
  end
end
