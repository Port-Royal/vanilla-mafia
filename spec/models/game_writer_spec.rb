require "rails_helper"

RSpec.describe GameWriter do
  let_it_be(:user) { create(:user) }
  let_it_be(:token) { create(:api_token, user:) }
  let_it_be(:other_token) { create(:api_token, user:) }

  describe "associations" do
    it { is_expected.to belong_to(:game) }
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:api_token).optional }
  end

  describe "validations" do
    subject { build(:game_writer) }

    it { is_expected.to validate_presence_of(:claimed_at) }
    it { is_expected.to validate_length_of(:web_id).is_at_most(64) }

    context "with neither a token nor a web id" do
      subject(:writer) { build(:game_writer, web_id: nil) }

      it "is invalid on the identity" do
        expect([ writer.valid?, writer.errors.details[:base] ]).to eq([ false, [ { error: :identity } ] ])
      end
    end

    context "with both a token and a web id" do
      subject(:writer) { build(:game_writer, api_token: token, web_id: "w1") }

      it "is invalid on the identity" do
        expect([ writer.valid?, writer.errors.details[:base] ]).to eq([ false, [ { error: :identity } ] ])
      end
    end

    context "with a token only" do
      subject(:writer) { build(:game_writer, :api, api_token: token) }

      it { is_expected.to be_valid }
    end

    context "with a blank web id and no token" do
      subject(:writer) { build(:game_writer, web_id: "") }

      it { is_expected.not_to be_valid }
    end
  end

  describe "dependents" do
    let!(:writer) { create(:game_writer) }

    it "is deleted with the game" do
      expect { writer.game.destroy! }.to change(described_class, :count).by(-1)
    end

    it "is deleted with the user" do
      expect { writer.user.destroy! }.to change(described_class, :count).by(-1)
    end
  end

  describe "#leads?" do
    it "is true while the claim is not released" do
      expect(build(:game_writer).leads?).to be(true)
    end

    it "is false once released" do
      expect(build(:game_writer, :released).leads?).to be(false)
    end
  end

  describe "#kind" do
    it "is api_token for a token" do
      expect(build(:game_writer, :api, api_token: token).kind).to eq("api_token")
    end

    it "is web for a browser" do
      expect(build(:game_writer).kind).to eq("web")
    end
  end

  describe "#held_by?" do
    context "with a token writer" do
      let(:writer) { build(:game_writer, :api, user:, api_token: token) }

      it "is held by the same token" do
        expect(writer.held_by?(GameWriter::Sender.api(token))).to be(true)
      end

      it "is not held by another token of the same user" do
        expect(writer.held_by?(GameWriter::Sender.api(other_token))).to be(false)
      end

      it "is not held by a browser" do
        expect(writer.held_by?(GameWriter::Sender.web(user, "w1"))).to be(false)
      end

      it "is not held by a browser without an id" do
        expect(writer.held_by?(GameWriter::Sender.web(user, nil))).to be(false)
      end
    end

    context "with a web writer" do
      let(:writer) { build(:game_writer, user:, web_id: "w1") }

      it "is held by the same web id of the same user" do
        expect(writer.held_by?(GameWriter::Sender.web(user, "w1"))).to be(true)
      end

      it "is not held by another user sending the same web id" do
        expect(writer.held_by?(GameWriter::Sender.web(create(:user), "w1"))).to be(false)
      end

      it "is not held by another web id" do
        expect(writer.held_by?(GameWriter::Sender.web(user, "w2"))).to be(false)
      end

      it "is not held by a token" do
        expect(writer.held_by?(GameWriter::Sender.api(token))).to be(false)
      end
    end
  end

  describe "#take" do
    let(:writer) { create(:game_writer, :released, web_id: "old", claimed_at: 1.hour.ago) }
    let(:now) { Time.zone.parse("2026-12-02 18:00:02") }
    let(:holder) { writer.reload.attributes.slice("user_id", "api_token_id", "web_id", "claimed_at", "released_at") }

    context "with a token" do
      before { writer.take(GameWriter::Sender.api(token), now) }

      it "makes the sender the writer from now on" do
        expect(holder).to eq("user_id" => user.id, "api_token_id" => token.id, "web_id" => nil, "claimed_at" => now, "released_at" => nil)
      end
    end

    context "with a browser" do
      let(:writer) { create(:game_writer, :api, :released, api_token: token, claimed_at: 1.hour.ago) }

      before { writer.take(GameWriter::Sender.web(user, "w9"), now) }

      it "makes the browser the writer from now on" do
        expect(holder).to eq("user_id" => user.id, "api_token_id" => nil, "web_id" => "w9", "claimed_at" => now, "released_at" => nil)
      end
    end
  end

  describe "#user_name" do
    context "with a user who claimed a player" do
      let(:writer) { build(:game_writer, user: build(:user, player: create(:player, name: "Анна"))) }

      it "is the player's name" do
        expect(writer.user_name).to eq("Анна")
      end
    end

    context "with a user without a player" do
      let(:writer) { build(:game_writer, user: build(:user, email: "wolf@example.com")) }

      it "is the email" do
        expect(writer.user_name).to eq("wolf@example.com")
      end
    end
  end
end
