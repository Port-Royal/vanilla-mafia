require "rails_helper"

RSpec.describe CompetitionVideo do
  describe "associations" do
    it { is_expected.to belong_to(:competition) }
  end

  describe "validations" do
    subject { build(:competition_video) }

    it { is_expected.to validate_presence_of(:url) }
  end

  describe "#url" do
    let(:video) { build(:competition_video, url:) }

    context "when it has surrounding spaces" do
      let(:url) { "  https://youtu.be/abc\t\n" }

      it { expect(video.url).to eq("https://youtu.be/abc") }
    end

    context "when it has no-break and zero-width spaces at both ends" do
      let(:url) { "\u00A0\u200Bhttps://youtu.be/abc\u200B\u00A0" }

      it { expect(video.url).to eq("https://youtu.be/abc") }
    end

    context "when it has a byte order mark in front" do
      let(:url) { "\uFEFFhttps://youtu.be/abc" }

      it { expect(video.url).to eq("https://youtu.be/abc") }
    end

    context "when it is only whitespace" do
      let(:url) { " \u00A0\u200B " }

      it { expect(video.url).to be_nil }

      it "reports it as blank" do
        video.valid?
        expect(video.errors.details[:url]).to eq([ { error: :blank } ])
      end
    end

    [ "https://www.youtube.com/watch?v=abc", "http://twitch.tv/videos/1", "HTTPS://vk.com/video-1_2" ].each do |address|
      context "when it is #{address}" do
        let(:url) { address }

        it { expect(video).to be_valid }
      end
    end

    [
      "youtube.com/watch?v=abc", "javascript:alert(1)", "ftp://example.com/video", "https://",
      "see https://youtu.be/abc", "https://youtu.be/abc more", "https://youtu.be/abc\njavascript:alert(1)",
      "https://youtu.be/a\u00A0b", "https://youtu.be/a\u200Bb"
    ].each do |address|
      context "when it is #{address.inspect}" do
        let(:url) { address }

        it "reports the address as invalid" do
          video.valid?
          expect(video.errors.details[:url]).to eq([ { error: :invalid, value: address } ])
        end
      end
    end
  end

  describe "#title" do
    let(:video) { build(:competition_video, title:) }

    context "when it has surrounding spaces of any kind" do
      let(:title) { "\u00A0 Финал \u200B" }

      it { expect(video.title).to eq("Финал") }
    end

    context "when it is only whitespace" do
      let(:title) { " \u200B" }

      it { expect(video.title).to be_nil }
    end

    context "when it is nil" do
      let(:title) { nil }

      it { expect(video).to be_valid }
    end
  end

  describe "#position" do
    let_it_be(:competition) { create(:competition) }
    let_it_be(:other_video) { create(:competition_video, position: 9) }

    context "when the competition has no videos" do
      let(:video) { create(:competition_video, competition:) }

      it { expect(video.position).to eq(1) }
    end

    context "when the competition already has videos" do
      let_it_be(:first) { create(:competition_video, competition:, position: 4) }
      let(:video) { create(:competition_video, competition:) }

      it { expect(video.position).to eq(5) }
    end

    context "when it is given" do
      let(:video) { create(:competition_video, competition:, position: 2) }

      it { expect(video.position).to eq(2) }
    end
  end
end
