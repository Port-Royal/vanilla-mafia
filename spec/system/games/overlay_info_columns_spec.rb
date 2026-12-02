require "rails_helper"

# The info block in the top-right corner: labels right-aligned, values left-aligned, and one vertical line between the
# columns that runs on unbroken from the first shown row to the last, whichever rows a setting or an empty value hides.
RSpec.describe "Game overlay info columns" do
  let_it_be(:game) { create(:game, game_number: 3, games_total: 10, table_number: 1, judge: "Mr. Wolf") }

  let(:settings) { {} }
  let(:columns) do
    page.evaluate_script(<<~JS)
      (() => {
        const info = getComputedStyle(document.getElementById("overlay-info"))
        const shown = [...document.querySelectorAll("#overlay-info .overlay-info-row")].filter((row) => getComputedStyle(row).display !== "none")
        const labels = shown.map((row) => row.querySelector(".overlay-info-label"))
        const values = shown.map((row) => row.querySelector(".overlay-info-value"))
        const rects = labels.map((label) => label.getBoundingClientRect())
        return {
          rows: shown.length,
          gaps: [info.rowGap, info.columnGap],
          labelAlign: [...new Set(labels.map((label) => getComputedStyle(label).textAlign))],
          valueAlign: [...new Set(values.map((value) => getComputedStyle(value).textAlign))],
          lines: [...new Set(labels.map((label) => `${getComputedStyle(label).borderRightWidth} ${getComputedStyle(label).borderRightStyle}`))],
          valueLines: [...new Set(values.map((value) => getComputedStyle(value).borderLeftWidth))],
          breaks: rects.slice(1).map((rect, index) => Math.abs(rect.top - rects[index].bottom)),
          lineX: [...new Set(rects.map((rect) => Math.round(rect.right)))].length
        }
      })()
    JS
  end

  before do
    game.update!(settings)
    visit overlay_game_path(game)
  end

  context "with every row shown" do
    it "aligns the labels right and the values left" do
      expect(columns.values_at("labelAlign", "valueAlign")).to eq([ [ "right" ], [ "left" ] ])
    end

    it "draws one line on the label side only" do
      expect(columns.values_at("lines", "valueLines")).to eq([ [ "1px solid" ], [ "0px" ] ])
    end

    it "leaves no gap between the rows or the columns" do
      expect(columns["gaps"]).to eq(%w[0px 0px])
    end

    it "runs the line unbroken down one edge", :aggregate_failures do
      expect(columns["rows"]).to eq(4)
      expect(columns["breaks"]).to all(be < 0.5)
      expect(columns["lineX"]).to eq(1)
    end
  end

  context "when a setting hides a row in the middle" do
    let(:settings) { { hide_game_info: true } }

    it "keeps the line unbroken over the remaining rows", :aggregate_failures do
      expect(columns["rows"]).to eq(3)
      expect(columns["breaks"]).to all(be < 0.5)
    end
  end
end
