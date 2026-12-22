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

  describe "deleting its API token" do
    let_it_be(:api_token) { create(:api_token) }
    let_it_be(:removal) { create(:music_removal, api_token:) }

    it "keeps the removal without the token" do
      ApiToken.where(id: api_token.id).delete_all
      expect(removal.reload.api_token_id).to be_nil
    end
  end
end
