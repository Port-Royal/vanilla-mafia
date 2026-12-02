require "rails_helper"

RSpec.describe GameWriterSerializer do
  let_it_be(:user) { create(:user, player: create(:player, name: "Mr. Wolf")) }
  let_it_be(:token) { create(:api_token, user:, name: "Pixel 8 стол 1") }
  let_it_be(:other_token) { create(:api_token, user:) }

  let(:claimed_at) { Time.utc(2026, 12, 2, 18, 0, 2, 4000) }
  let(:api_writer) { build(:game_writer, :api, user:, api_token: token, claimed_at:) }
  let(:web_writer) { build(:game_writer, user:, web_id: "w1", claimed_at:) }

  describe "#for_api" do
    context "without a writer" do
      it "is nil" do
        expect(described_class.new(nil).for_api(GameWriter::Sender.api(token))).to be_nil
      end
    end

    context "with a token writer asked by its token" do
      it "names the device and says it is you" do
        expect(described_class.new(api_writer).for_api(GameWriter::Sender.api(token)))
          .to eq(kind: "api_token", device: "Pixel 8 стол 1", user: "Mr. Wolf", claimed_at: "2026-12-02T18:00:02.004Z", you: true)
      end
    end

    context "with a token writer asked by another token" do
      it "says it is not you" do
        expect(described_class.new(api_writer).for_api(GameWriter::Sender.api(other_token))).to include(you: false)
      end
    end

    context "with a web writer" do
      it "has no device and no web id" do
        expect(described_class.new(web_writer).for_api(GameWriter::Sender.api(token)))
          .to eq(kind: "web", user: "Mr. Wolf", claimed_at: "2026-12-02T18:00:02.004Z", you: false)
      end
    end

    context "with a released claim" do
      let(:writer) { build(:game_writer, :api, user:, api_token: token, claimed_at:, released_at: Time.utc(2026, 12, 2, 19, 1, 2)) }

      it "says when it was released" do
        expect(described_class.new(writer).for_api(GameWriter::Sender.api(token))).to include(released_at: "2026-12-02T19:01:02.000Z")
      end
    end
  end

  describe "#for_judges" do
    context "without a writer" do
      it "is nil" do
        expect(described_class.new(nil).for_judges).to be_nil
      end
    end

    context "with a web writer" do
      it "carries the web id and the user id for the page to know itself" do
        expect(described_class.new(web_writer).for_judges)
          .to eq(kind: "web", user: "Mr. Wolf", claimed_at: "2026-12-02T18:00:02.004Z", web_id: "w1", user_id: user.id)
      end
    end

    context "with a token writer" do
      it "names the device" do
        expect(described_class.new(api_writer).for_judges)
          .to eq(kind: "api_token", device: "Pixel 8 стол 1", user: "Mr. Wolf", claimed_at: "2026-12-02T18:00:02.004Z")
      end
    end

    context "with a released claim" do
      let(:writer) { build(:game_writer, user:, web_id: "w1", claimed_at:, released_at: Time.utc(2026, 12, 2, 19, 1, 2)) }

      it "says when it was released" do
        expect(described_class.new(writer).for_judges).to include(released_at: "2026-12-02T19:01:02.000Z")
      end
    end

    context "in another time zone" do
      let(:json) { Time.use_zone("Europe/Moscow") { described_class.new(build(:game_writer, user:, web_id: "w1", claimed_at:, released_at: claimed_at)).for_judges } }

      it "writes the times as UTC text" do
        expect(json.to_json).to include('"claimed_at":"2026-12-02T18:00:02.004Z"', '"released_at":"2026-12-02T18:00:02.004Z"')
      end
    end
  end
end
