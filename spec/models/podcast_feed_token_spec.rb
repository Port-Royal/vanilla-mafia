require "rails_helper"

RSpec.describe PodcastFeedToken, type: :model do
  describe "validations" do
    subject { build(:podcast_feed_token) }

    it { is_expected.to validate_uniqueness_of(:user_id) }
  end

  describe "associations" do
    it { is_expected.to belong_to(:user) }
  end

  describe "token generation" do
    it "generates a token on create" do
      token = create(:podcast_feed_token)
      expect(token.token).to be_present
      expect(token.token.length).to be >= 24
    end

    it "generates unique tokens" do
      token1 = create(:podcast_feed_token)
      token2 = create(:podcast_feed_token)
      expect(token1.token).not_to eq(token2.token)
    end
  end

  describe "#revoke!" do
    let(:token) { create(:podcast_feed_token) }

    it "sets revoked_at to current time" do
      token.revoke!
      expect(token.revoked_at).to be_within(1.second).of(Time.current)
    end
  end

  describe ".find_or_create_for!" do
    let_it_be(:user) { create(:user) }

    context "when the user has no token" do
      it "creates one" do
        expect { described_class.find_or_create_for!(user) }.to change(described_class, :count).by(1)
      end

      it "returns the token of that user" do
        expect(described_class.find_or_create_for!(user).user).to eq(user)
      end
    end

    context "when the user already has a token" do
      let!(:existing) { create(:podcast_feed_token, user: user) }

      it "returns the existing token" do
        expect(described_class.find_or_create_for!(user)).to eq(existing)
      end

      context "when looking the token up" do
        before do
          allow(described_class).to receive(:create!).and_call_original
          described_class.find_or_create_for!(user)
        end

        it "does not attempt an insert" do
          expect(described_class).not_to have_received(:create!)
        end
      end
    end

    context "when another request creates the token after the lookup" do
      let!(:existing) { create(:podcast_feed_token, user: user) }

      # The first lookup misses; the lookup after the failed insert sees the row.
      before { allow(described_class).to receive(:find_by).and_return(nil, existing) }

      it "returns the token the other request created" do
        expect(described_class.find_or_create_for!(user)).to eq(existing)
      end

      it "does not create a second token" do
        expect { described_class.find_or_create_for!(user) }.not_to change(described_class, :count)
      end
    end

    context "when the insert hits the unique index" do
      let!(:existing) { create(:podcast_feed_token, user: user) }

      before do
        allow(described_class).to receive(:find_by).and_return(nil, existing)
        allow(described_class).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)
      end

      it "returns the token the other request created" do
        expect(described_class.find_or_create_for!(user)).to eq(existing)
      end
    end

    context "when the insert fails for another reason" do
      let!(:existing) { create(:podcast_feed_token, user: user) }

      before do
        allow(described_class).to receive(:find_by).and_return(nil, existing)
        allow(described_class).to receive(:create!).and_raise(ActiveRecord::ConnectionNotEstablished)
      end

      it "lets the error through" do
        expect { described_class.find_or_create_for!(user) }.to raise_error(ActiveRecord::ConnectionNotEstablished)
      end
    end
  end

  describe "#reissue!" do
    context "when the token is revoked" do
      let(:token) { create(:podcast_feed_token, revoked_at: 1.day.ago) }
      let!(:old_value) { token.token }

      before { token.reissue! }

      it "clears revoked_at" do
        expect(token.reload.revoked_at).to be_nil
      end

      it "replaces the token value" do
        expect(token.reload.token).not_to eq(old_value)
      end

      it "makes the token findable among active tokens by its new value" do
        expect(described_class.active.find_by(token: token.token)).to eq(token)
      end

      context "when another revoked token is reissued too" do
        let(:other) { create(:podcast_feed_token, revoked_at: 1.day.ago) }

        before { other.reissue! }

        it "gives each reissued token its own value" do
          expect(other.token).not_to eq(token.token)
        end
      end

      it "no longer finds the token by its old value" do
        expect(described_class.find_by(token: old_value)).to be_nil
      end
    end

    context "when the token is active" do
      let(:token) { create(:podcast_feed_token) }
      let!(:value) { token.token }

      before { token.reissue! }

      it "leaves the token value unchanged" do
        expect(token.reload.token).to eq(value)
      end
    end

    context "when a stale copy is reissued after another request reissued the token" do
      let(:token) { create(:podcast_feed_token, revoked_at: 1.day.ago) }
      let!(:stale_copy) { described_class.find(token.id) }
      let!(:shown_value) do
        token.reissue!
        token.token
      end

      before { stale_copy.reissue! }

      it "keeps the value the other request reissued" do
        expect(token.reload.token).to eq(shown_value)
      end

      it "leaves the stale copy holding the current value" do
        expect(stale_copy.token).to eq(shown_value)
      end
    end
  end

  describe "#revoked?" do
    let(:token) { create(:podcast_feed_token) }

    context "when not revoked" do
      it "returns false" do
        expect(token.revoked?).to be(false)
      end
    end

    context "when revoked" do
      before { token.revoke! }

      it "returns true" do
        expect(token.revoked?).to be(true)
      end
    end
  end

  describe ".active" do
    let!(:active_token) { create(:podcast_feed_token) }
    let!(:revoked_token) { create(:podcast_feed_token, revoked_at: 1.day.ago) }

    it "returns only non-revoked tokens" do
      expect(described_class.active).to eq([ active_token ])
    end
  end
end
