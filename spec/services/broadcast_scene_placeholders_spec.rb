require "rails_helper"

RSpec.describe BroadcastScenePlaceholders do
  let_it_be(:season) { create(:competition, :season, name: "Сезон 7", started_on: Date.new(2026, 9, 1)) }
  let_it_be(:series) do
    create(:competition, :series, name: "Серия 2", parent: season, started_on: Date.new(2026, 10, 1), ended_on: Date.new(2026, 10, 20))
  end
  let_it_be(:stage) { create(:competition, :round, name: "Финал серии", parent: series) }
  let_it_be(:other_series) { create(:competition, :series, name: "Серия 3", parent: season) }

  let(:placeholders) { described_class.new(competition) }
  let(:competition) { series }

  describe "#call" do
    subject(:result) { placeholders.call(text) }

    context "with the competition names" do
      let(:text) { "{competition} / {stage} / {parent} / {root}" }

      it { is_expected.to eq("Серия 2 / Серия 2 / Сезон 7 / Сезон 7") }
    end

    context "with the kind" do
      let(:text) { "{kind}" }

      it { is_expected.to eq(I18n.t("activerecord.attributes.competition.kinds.series")) }
    end

    context "with the dates of a finished competition" do
      let(:text) { "{dates}" }

      it { is_expected.to eq("01.10.2026 – 20.10.2026") }
    end

    context "with the dates of a running competition" do
      let(:competition) { season }
      let(:text) { "{dates}" }

      it { is_expected.to eq(I18n.t("competitions.redesign.since", date: "01.09.2026")) }
    end

    context "with the dates of an undated competition" do
      let(:competition) { other_series }
      let(:text) { "[{dates}]" }

      it { is_expected.to eq("[]") }
    end

    context "with a root competition" do
      let(:competition) { season }
      let(:text) { "[{parent}] [{root}]" }

      it { is_expected.to eq("[] [Сезон 7]") }
    end

    context "with the judges" do
      let(:text) { "{judges}" }

      before do
        create(:game, competition: series, judge: "Пётр")
        create(:game, competition: series, judge: "Анна")
        create(:game, competition: stage, judge: "Борис")
        create(:game, competition: stage, judge: " Анна ")
        create(:game, competition: series, judge: "")
        create(:game, competition: series, judge: "  ")
        create(:game, competition: series, judge: nil)
        create(:game, competition: other_series, judge: "Вера")
      end

      it "lists every judge of the competition and its stages once, in order" do
        expect(result).to eq("Анна, Борис, Пётр")
      end
    end

    context "with no judges" do
      let(:text) { "[{judges}]" }

      it { is_expected.to eq("[]") }
    end

    context "with a placeholder used twice" do
      let(:text) { "{competition}: {competition}" }

      it { is_expected.to eq("Серия 2: Серия 2") }
    end

    context "with unknown placeholders and braces" do
      let(:text) { "{name} {Competition} { competition } {} {{competition}}" }

      it { is_expected.to eq("{name} {Competition} { competition } {} {Серия 2}") }
    end

    context "with text across lines" do
      let(:text) { "Судьи:\n{judges}" }

      it { is_expected.to eq("Судьи:\n") }
    end

    context "with no text" do
      let(:text) { nil }

      it { is_expected.to eq("") }
    end

    context "without a competition" do
      let(:competition) { nil }
      let(:text) { "[{competition}|{stage}|{parent}|{root}|{dates}|{judges}|{kind}] {other}" }

      it { is_expected.to eq("[||||||] {other}") }
    end
  end

  describe "#call with HTML in the names" do
    let_it_be(:tagged) { create(:competition, :series, name: "<b>Серия</b>") }

    let(:competition) { tagged }

    it "returns the names as they are, for the page to escape" do
      expect(placeholders.call("{competition}")).to eq("<b>Серия</b>")
    end
  end

  describe "the judges query" do
    include SqlQueries

    let(:queries) { queries_during { placeholders.call("{judges} {judges}") } }

    it "runs once however often the judges are used" do
      expect(queries.grep(/FROM "games"/).size).to eq(1)
    end
  end

  describe "KEYS" do
    it { expect(described_class::KEYS).to eq(%w[competition stage parent root dates judges kind]) }
  end
end
