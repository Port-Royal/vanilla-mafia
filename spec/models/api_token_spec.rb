require "rails_helper"

RSpec.describe ApiToken do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to have_many(:game_writers).dependent(:delete_all) }
    it { is_expected.to have_many(:game_host_states).dependent(:delete_all) }
    it { is_expected.to have_many(:music_removals).dependent(:nullify) }
    it { is_expected.to have_one(:music_device).dependent(:delete) }
  end

  describe "validations" do
    subject { build(:api_token) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_length_of(:name).is_at_most(described_class::NAME_MAX_LENGTH) }
  end

  describe "PREFIX" do
    it "is frozen" do
      expect(described_class::PREFIX).to be_frozen
    end
  end

  describe "NAME_MAX_LENGTH" do
    it "is 100 characters" do
      expect(described_class::NAME_MAX_LENGTH).to eq(100)
    end
  end

  describe "creation" do
    let_it_be(:token) { create(:api_token) }
    let_it_be(:other) { create(:api_token) }

    it "exposes the value with the vm_pat_ prefix" do
      expect(token.value).to start_with("vm_pat_")
    end

    it "makes a value of 32 random characters after the prefix" do
      expect(token.value.delete_prefix("vm_pat_")).to match(/\A[1-9A-HJ-NP-Za-km-z]{32}\z/)
    end

    it "stores the SHA-256 digest of the value" do
      expect(token.token_digest).to eq(Digest::SHA256.hexdigest(token.value))
    end

    it "does not store the value" do
      expect(described_class.find(token.id).value).to be_nil
    end

    it "makes a different value for every token" do
      expect(other.value).not_to eq(token.value)
    end
  end

  describe "saving an existing token" do
    let(:token) { create(:api_token) }

    it "keeps the digest" do
      expect { described_class.find(token.id).update!(name: "Renamed") }.not_to(change { token.reload.token_digest })
    end
  end

  describe ".digest" do
    it "is the hex SHA-256 of the value" do
      expect(described_class.digest("vm_pat_abc")).to eq(Digest::SHA256.hexdigest("vm_pat_abc"))
    end
  end

  describe ".active" do
    let_it_be(:active) { create(:api_token) }
    let_it_be(:revoked) { create(:api_token, revoked_at: 1.day.ago) }

    it "returns only tokens that are not revoked" do
      expect(described_class.active).to contain_exactly(active)
    end
  end

  describe ".authenticate" do
    let_it_be(:token) { create(:api_token) }
    let_it_be(:value) { token.value }

    context "with the value of an active token" do
      it "returns the token" do
        expect(described_class.authenticate(value)).to eq(token)
      end
    end

    context "with an unknown value" do
      it "returns nil" do
        expect(described_class.authenticate("#{value}x")).to be_nil
      end
    end

    context "with the value of a revoked token" do
      let_it_be(:revoked) { create(:api_token, revoked_at: 1.minute.ago) }

      it "returns nil" do
        expect(described_class.authenticate(revoked.value)).to be_nil
      end
    end
  end

  describe "#revoke!" do
    let(:token) { create(:api_token) }

    it "sets revoked_at to the current time" do
      freeze_time do
        token.revoke!
        expect(token.reload.revoked_at).to eq(Time.current)
      end
    end
  end

  describe "#touch_last_used!" do
    let(:token) { create(:api_token, last_used_at:) }
    let(:now) { Time.zone.local(2026, 12, 2, 18, 4, 0) }

    before { token.touch_last_used!(now) }

    context "when the token was never used" do
      let(:last_used_at) { nil }

      it "records the time" do
        expect(token.reload.last_used_at).to eq(now)
      end
    end

    context "when the last use was a minute ago" do
      let(:last_used_at) { now - 1.minute }

      it "records the time" do
        expect(token.reload.last_used_at).to eq(now)
      end
    end

    context "when the last use was less than a minute ago" do
      let(:last_used_at) { now - 59.seconds }

      it "keeps the earlier time" do
        expect(token.reload.last_used_at).to eq(now - 59.seconds)
      end
    end

    context "when called without a time" do
      let(:last_used_at) { nil }
      let(:other) { create(:api_token) }

      it "records the current time" do
        freeze_time do
          other.touch_last_used!
          expect(other.reload.last_used_at).to eq(Time.current)
        end
      end
    end
  end
end
