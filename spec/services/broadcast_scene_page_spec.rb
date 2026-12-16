require "rails_helper"

RSpec.describe BroadcastScenePage do
  subject(:page) { described_class.new(html, base_href: "/broadcast/tables/1/styles/zima/files/", state_url: "/broadcast/tables/1/state.json", version: "abc") }

  let(:base) { '<base href="/broadcast/tables/1/styles/zima/files/">' }
  let(:reload) do
    <<~HTML
      <script type="module">
      #{described_class::LIVE_RELOAD}
      startLiveReload({"url":"/broadcast/tables/1/state.json","version":"abc"})
      </script>
    HTML
  end

  describe "#to_s" do
    context "with a whole page" do
      let(:html) { %(<!doctype html>\n<html lang="ru">\n<head data-x="1">\n<meta charset="utf-8">\n</head>\n<body>\n<p>Скоро</p>\n</body>\n</html>\n) }

      it "points relative addresses at the style's files first thing in the head and reloads from the end of the body" do
        expect(page.to_s).to eq(%(<!doctype html>\n<html lang="ru">\n<head data-x="1">#{base}\n<meta charset="utf-8">\n</head>\n<body>\n<p>Скоро</p>\n#{reload}</body>\n</html>\n))
      end
    end

    context "with capital tags" do
      let(:html) { %(<HTML><HEAD></HEAD><BODY>x</BODY ></HTML>) }

      it { expect(page.to_s).to eq(%(<HTML><HEAD>#{base}</HEAD><BODY>x#{reload}</BODY ></HTML>)) }
    end

    context "with a header element and no head" do
      let(:html) { %(<html><header></header><body></body></html>) }

      it { expect(page.to_s).to start_with(%(<html>#{base}<header>)) }
    end

    context "without a head" do
      let(:html) { %(<!DOCTYPE html><html><body>x</body></html>) }

      it { expect(page.to_s).to start_with(%(<!DOCTYPE html><html>#{base}<body>)) }
    end

    context "with only a doctype" do
      let(:html) { %(<!doctype html><p>x</p>) }

      it { expect(page.to_s).to eq(%(<!doctype html>#{base}<p>x</p>#{reload})) }
    end

    context "with a bare fragment" do
      let(:html) { %(<p>x</p>) }

      it { expect(page.to_s).to eq(%(#{base}<p>x</p>#{reload})) }
    end

    context "with the closing body tag written twice" do
      let(:html) { %(<head></head><body><!-- </body> --></body>) }

      it { expect(page.to_s).to end_with(%(<!-- </body> -->#{reload}</body>)) }
    end

    context "with bytes that are not UTF-8" do
      let(:html) { "<head></head><p>\xFF</p>".b }

      it { expect(page.to_s).to include("<p>\uFFFD</p>") }
      it { expect(page.to_s.encoding).to eq(Encoding::UTF_8) }
    end

    context "with the head tag written twice" do
      let(:html) { %(<head></head><head></head>) }

      it { expect(page.to_s).to start_with(%(<head>#{base}</head><head></head>)) }
    end

    context "with the downloaded bytes" do
      let(:html) { "<head></head>".b }

      before { page.to_s }

      it "leaves them as they were" do
        expect(html.encoding).to eq(Encoding::BINARY)
      end
    end

    context "with UTF-8 read as bytes" do
      let(:html) { "<head></head><p>Скоро</p>".b }

      it { expect(page.to_s).to include("<p>Скоро</p>") }
    end
  end

  describe "the reload script" do
    it { expect(described_class::LIVE_RELOAD).to eq(Rails.root.join("app/javascript/broadcast/live_reload.js").read) }
    it { expect(described_class::LIVE_RELOAD).not_to include("</script") }
  end

  context "with an address that needs escaping" do
    subject(:page) { described_class.new("<head></head>", base_href: %(/a"b/), state_url: "</script>", version: "v") }

    it { expect(page.to_s).to include(%(<base href="/a&quot;b/">)) }
    it { expect(page.to_s).to include(%(startLiveReload({"url":"\\u003c/script\\u003e","version":"v"}))) }

    context "when Rails would leave HTML characters in JSON alone" do
      around do |example|
        ActiveSupport.escape_html_entities_in_json = false
        example.run
      ensure
        ActiveSupport.escape_html_entities_in_json = true
      end

      it { expect(page.to_s).not_to include(%("</script>")) }
    end
  end
end
