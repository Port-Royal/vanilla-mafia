require "rails_helper"

RSpec.describe MusicRemoval do
  describe "associations" do
    subject { build(:music_removal) }

    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:api_token).optional }
    it { is_expected.to belong_to(:music_track) }
  end

  describe "validations" do
    subject { build(:music_removal) }

    it { is_expected.to validate_presence_of(:client_id) }
    it { is_expected.to validate_length_of(:client_id).is_at_most(64) }

    it do
      expect(subject).to define_enum_for(:status).with_values(pending: "pending", done: "done", failed: "failed")
                                                 .backed_by_column_of_type(:string).validating
    end
  end

  describe "#finish!" do
    let(:removal) { create(:music_removal) }

    it "ends the removal done with the outcome" do
      freeze_time do
        removal.finish!("removed")
        expect(removal.reload).to have_attributes(status: "done", outcome: "removed", completed_at: Time.current, next_attempt_at: nil)
      end
    end
  end

  describe ".due" do
    let_it_be(:due) { create(:music_removal, next_attempt_at: 1.minute.ago) }
    let_it_be(:due_now) { create(:music_removal) }
    let_it_be(:later) { create(:music_removal, next_attempt_at: 1.minute.from_now) }
    let_it_be(:waiting) { create(:music_removal, next_attempt_at: nil) }
    let_it_be(:done) { create(:music_removal, status: "done", next_attempt_at: 1.minute.ago) }
    let_it_be(:failed) { create(:music_removal, status: "failed", next_attempt_at: 1.minute.ago) }

    it "lists the pending removals whose next attempt has come" do
      freeze_time do
        due_now.update!(next_attempt_at: Time.current)
        expect(described_class.due).to contain_exactly(due, due_now)
      end
    end
  end

  describe ".of_source" do
    let_it_be(:removal) { create(:music_removal) }
    let_it_be(:other) { create(:music_removal) }

    it "lists the removals of the source's tracks" do
      expect(described_class.of_source(removal.music_track.music_playlist.music_source)).to eq([ removal ])
    end
  end

  describe "#due?" do
    it "is true for a pending removal whose next attempt has come" do
      freeze_time { expect(build(:music_removal, next_attempt_at: Time.current).due?).to be(true) }
    end

    it "is true for a past next attempt" do
      expect(build(:music_removal, next_attempt_at: 1.second.ago).due?).to be(true)
    end

    it "is false before the next attempt" do
      expect(build(:music_removal, next_attempt_at: 1.second.from_now).due?).to be(false)
    end

    it "is false while waiting for a reconnect" do
      expect(build(:music_removal, next_attempt_at: nil).due?).to be(false)
    end

    it "is false once finished" do
      expect(build(:music_removal, status: "done", next_attempt_at: 1.minute.ago).due?).to be(false)
    end
  end

  describe "#fail!" do
    let(:removal) { create(:music_removal) }

    it "ends the removal failed with the error code" do
      freeze_time do
        removal.fail!("forbidden")
        expect(removal.reload).to have_attributes(status: "failed", outcome: "forbidden", completed_at: Time.current, next_attempt_at: nil)
      end
    end
  end

  describe "deleting its API token" do
    let_it_be(:api_token) { create(:api_token) }
    let_it_be(:removal) { create(:music_removal, api_token:) }

    it "keeps the removal without the token" do
      ApiToken.where(id: api_token.id).delete_all
      expect(removal.reload.api_token_id).to be_nil
    end
  end
end
