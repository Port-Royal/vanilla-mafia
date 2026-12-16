require "rails_helper"

RSpec.describe BroadcastTable do
  subject(:table) { described_class.new(number) }

  let_it_be(:season) { create(:competition, :season, name: "Сезон 6") }
  let_it_be(:series) { create(:competition, :series, name: "Серия 1", parent: season) }
  let_it_be(:tournament) { create(:competition, :tournament, name: "Кубок") }

  let(:number) { 2 }

  describe "#info and #cover" do
    context "when a game is on at the table" do
      let!(:settings) { create(:broadcast_setting, competition: tournament, start_time: "16:40") }
      let!(:game) { create(:game, competition: series, table_number: 2, played_on: Date.new(2026, 12, 5), judge: "Маринад", game_number: 3) }

      before { allow(Game).to receive(:current_at_table).with(2).and_return(game) }

      it "describes the game, its competition and the start" do
        expect(table.info).to eq(
          "table" => "2", "game" => "3", "judge" => "Маринад", "stage" => "Серия 1", "season" => "Сезон 6",
          "kind" => I18n.t("activerecord.attributes.competition.kinds.series"), "date" => "05.12.2026", "start" => "16:40"
        )
      end

      it "fills the cover from the same data" do
        expect(table.cover).to eq("type" => "Серия 1", "title" => "05.12.2026", "time" => "16:40", "judge" => "Маринад", "subtitle" => "Сезон 6")
      end
    end

    context "when the game has no judge" do
      let!(:game) { create(:game, competition: tournament, table_number: 2, played_on: Date.current, judge: nil) }

      it { expect(table.info["judge"]).to eq("") }
    end

    context "when no game is on: the settings' competition, today" do
      let!(:settings) { create(:broadcast_setting, competition: tournament) }

      it do
        expect(table.info).to eq(
          "table" => "2", "game" => "", "judge" => "", "stage" => "Кубок", "season" => "Кубок",
          "kind" => I18n.t("activerecord.attributes.competition.kinds.tournament"), "date" => Date.current.strftime("%d.%m.%Y"), "start" => ""
        )
      end

      it "leaves the subtitle out when the stage is the whole competition" do
        expect(table.cover["subtitle"]).to eq("")
      end
    end

    context "when the stage is named like its season" do
      let_it_be(:cup) { create(:competition, :season, name: "Финал") }
      let_it_be(:final) { create(:competition, :series, name: "Финал", parent: cup) }
      let!(:settings) { create(:broadcast_setting, competition: final) }

      it { expect(table.cover["subtitle"]).to eq("") }
    end

    context "when there is neither a game nor a competition" do
      it { expect(table.info.values_at("stage", "season", "kind")).to eq([ "", "", "" ]) }
      it { expect(table.cover.values_at("type", "subtitle")).to eq([ "", "" ]) }
    end
  end

  describe "the documented keys" do
    it { expect(table.info.keys).to eq(described_class::INFO_KEYS) }
    it { expect(table.club.keys).to eq(described_class::CLUB_KEYS) }
  end

  describe "#club" do
    context "with the settings filled" do
      let!(:settings) { create(:broadcast_setting, club_name: "ЧиМафия", city: "Чиангмай", telegram: "@ru_chimafia", season_line: "Сезон 6 · «Зимний»") }

      it { expect(table.club).to eq("name" => "ЧиМафия", "city" => "Чиангмай", "telegram" => "@ru_chimafia", "season" => "Сезон 6 · «Зимний»") }
    end

    context "without settings" do
      it { expect(table.club).to eq("name" => "", "city" => "", "telegram" => "", "season" => "") }
    end
  end

  describe "#script" do
    let!(:settings) { create(:broadcast_setting, club_name: %(Клуб "</script><script>alert(1)</script>), competition: tournament) }
    let!(:game) { create(:game, competition: tournament, table_number: 2, played_on: Date.current, judge: %(Судья"; alert(1); //)) }

    it "declares the club and fills the marked elements" do
      expect(table.script("club.js")).to eq(<<~JS)
        // Written by the site from the broadcast settings and the game at table 2.
        const CLUB = #{ERB::Util.json_escape(table.club.to_json)};
        window.INFO = #{ERB::Util.json_escape(table.info.to_json)};
        for (const el of document.querySelectorAll("[data-club]")) el.textContent = CLUB[el.dataset.club] || "";
        for (const el of document.querySelectorAll("[data-info]")) el.textContent = window.INFO[el.dataset.info] || "";
      JS
    end

    it "keeps text from the settings inside the JSON strings" do
      expect(table.script("club.js")).not_to include("</script>")
    end

    it "keeps a judge's name inside its JSON string" do
      expect(table.script("club.js")).to include('"judge":"Судья\"; alert(1); //"')
    end

    it "gives the cover its data" do
      expect(table.script("cover_data.js")).to eq("window.COVER = #{ERB::Util.json_escape(table.cover.to_json)};\n")
    end

    it { expect(table.script("snow.js")).to be_nil }

    context "when Rails would leave HTML characters in JSON alone" do
      around do |example|
        ActiveSupport.escape_html_entities_in_json = false
        example.run
      ensure
        ActiveSupport.escape_html_entities_in_json = true
      end

      it { expect(table.script("club.js")).not_to include("</script>") }
    end
  end

  describe "files" do
    let_it_be(:fallback) { create(:broadcast_style, :fallback, fixtures: %w[classic/soon.html classic/night.html classic/logo.png]) }
    let_it_be(:winter) { create(:broadcast_style, fixtures: %w[winter/soon.html winter/snow.js]) }

    let!(:settings) { create(:broadcast_setting, active_style: winter) }

    describe "#scene" do
      it { expect(table.scene("soon").download).to include("Winter soon") }
      it { expect(table.scene("night").download).to include("Classic night") }
      it { expect(table.scene("tech")).to be_nil }
    end

    describe "#file" do
      it { expect(table.file("snow.js").record).to eq(winter) }
      it { expect(table.file("logo.png").record).to eq(fallback) }
      it { expect(table.file("missing.png")).to be_nil }
    end

    describe "the settings' images" do
      before do
        settings.logo.attach(io: StringIO.new(Rails.root.join("spec/fixtures/files/broadcast/qr.png").binread), filename: "my_logo.png")
        settings.telegram_qr.attach(io: StringIO.new(Rails.root.join("spec/fixtures/files/broadcast/qr.png").binread), filename: "qr.png")
      end

      it { expect(table.file("logo.png").record).to eq(settings) }
      it { expect(table.file("telegram.png").name).to eq("telegram_qr") }
    end

    describe "#scene_names" do
      it { expect(table.scene_names).to eq(%w[night soon]) }
    end

    context "with a style other than the active one" do
      subject(:table) { described_class.new(number, style: fallback) }

      it { expect(table.scene("soon").download).to include("Classic soon") }
    end

    context "without any style" do
      before { BroadcastStyle.update_all(fallback: false) }

      let!(:settings) { create(:broadcast_setting) }

      it { expect(table.scene("soon")).to be_nil }
      it { expect(table.file("logo.png")).to be_nil }
      it { expect(table.scene_names).to eq([]) }
    end
  end

  describe "#version" do
    let!(:fallback) { create(:broadcast_style, :fallback) }
    let!(:winter) { create(:broadcast_style) }

    let!(:settings) { create(:broadcast_setting, competition: tournament) }
    let!(:game) { create(:game, competition: tournament, table_number: 2, played_on: Date.current, judge: "Маринад") }
    let!(:before_change) { described_class.new(number).version }
    let(:after_change) { described_class.new(number).version }

    it { expect(before_change).to match(/\A\h{64}\z/) }
    it { expect(after_change).to eq(before_change) }

    context "when the style changes" do
      before { settings.update!(active_style: winter) }

      it { expect(after_change).not_to eq(before_change) }
    end

    context "when the judge changes" do
      before { game.update!(judge: "Другой") }

      it { expect(after_change).not_to eq(before_change) }
    end

    context "when the club changes" do
      before { settings.update!(city: "Бангкок") }

      it { expect(after_change).not_to eq(before_change) }
    end

    context "when the fallback style's files change" do
      before { fallback.files.attach(io: StringIO.new("<p>x</p>"), filename: "tech.html") }

      it { expect(after_change).not_to eq(before_change) }
    end

    context "when an image is uploaded" do
      before do
        travel 1.second do
          settings.logo.attach(io: StringIO.new(Rails.root.join("spec/fixtures/files/broadcast/qr.png").binread), filename: "logo.png")
        end
      end

      it { expect(after_change).not_to eq(before_change) }
    end

    context "when everything a table shows is asked for" do
      let(:table) { described_class.new(number, style: winter) }

      before do
        allow(Game).to receive(:current_at_table).and_call_original
        allow(BroadcastStyle).to receive(:fallback_style).and_call_original
        [ table.version, table.cover, table.scene_names, table.file("x.css") ]
      end

      it "looks up the table's game once" do
        expect(Game).to have_received(:current_at_table).once
      end

      it "looks up the fallback style once" do
        expect(BroadcastStyle).to have_received(:fallback_style).once
      end
    end

    context "with another table" do
      let(:after_change) { described_class.new(3).version }

      it { expect(after_change).not_to eq(before_change) }
    end
  end
end
