require "rails_helper"

RSpec.describe MusicDevice do
  describe "associations" do
    subject { build(:music_device) }

    it { is_expected.to belong_to(:api_token) }
    it { is_expected.to have_many(:music_library_entries).dependent(:delete_all) }
  end

  describe "deleting its API token" do
    let!(:device) { create(:music_device) }
    let!(:entry) { create(:music_library_entry, music_device: device) }

    it "deletes the device and its library at the database level" do
      ApiToken.where(id: device.api_token_id).delete_all
      expect([ described_class.exists?(device.id), MusicLibraryEntry.exists?(entry.id) ]).to eq([ false, false ])
    end
  end

  describe "a second device of the same token" do
    let_it_be(:device) { create(:music_device) }

    it "is refused by the database" do
      expect { described_class.create!(api_token: device.api_token) }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "a push token registered twice" do
    let_it_be(:device) { create(:music_device, fcm_token: "fcm-1") }

    it "is refused by the database" do
      expect { create(:music_device, fcm_token: "fcm-1") }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe ".pushable" do
    let_it_be(:user) { create(:user) }
    let_it_be(:with_token) { create(:music_device, api_token: create(:api_token, user:), fcm_token: "fcm-1") }
    let_it_be(:without_token) { create(:music_device, api_token: create(:api_token, user:)) }
    let_it_be(:revoked) { create(:music_device, api_token: create(:api_token, user:, revoked_at: 1.minute.ago), fcm_token: "fcm-2") }

    it "holds the devices with a push token of active API tokens" do
      expect(described_class.pushable).to contain_exactly(with_token)
    end
  end

  describe ".active" do
    let_it_be(:active) { create(:music_device) }
    let_it_be(:revoked) { create(:music_device, api_token: create(:api_token, revoked_at: 1.minute.ago)) }

    it "holds the devices of active API tokens" do
      expect(described_class.active).to contain_exactly(active)
    end
  end

  describe ".of_user" do
    let_it_be(:user) { create(:user) }
    let_it_be(:own) { create(:music_device, api_token: create(:api_token, user:)) }
    let_it_be(:other) { create(:music_device) }

    it "holds the devices of the user's API tokens" do
      expect(described_class.of_user(user)).to contain_exactly(own)
    end
  end

  describe "#drop_push!" do
    let!(:device) { create(:music_device, fcm_token: "fcm-1", fcm_token_registered_at: 1.day.ago, app_version: "1.7.0") }

    it "forgets the push token and keeps the rest" do
      device.drop_push!
      expect(device.reload).to have_attributes(fcm_token: nil, fcm_token_registered_at: nil, app_version: "1.7.0")
    end
  end
end
