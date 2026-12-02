import { describe, expect, it } from "vitest"
import { byStage, coloredSeat, escapeHtml, fill, stageLabel } from "../../../app/javascript/live_protocol/html.js"

const texts = { strip: { deal: "Договорка", zero: "Нулевой круг", night: "Ночь %{number}", day: "День <%{number}>" } }

describe("escapeHtml", () => {
  it("escapes the characters that make markup", () => {
    expect(escapeHtml(`<a href="x">'&'</a>`)).toBe("&lt;a href=&quot;x&quot;&gt;&#39;&amp;&#39;&lt;/a&gt;")
  })

  it("turns nothing into an empty string", () => {
    expect([escapeHtml(null), escapeHtml(undefined), escapeHtml(0)]).toEqual(["", "", "0"])
  })
})

describe("fill", () => {
  it("puts every value in, escaped, wherever it is named", () => {
    expect(fill("%{a} и %{b}, снова %{a}", { a: "<1>", b: 2 })).toBe("&lt;1&gt; и 2, снова &lt;1&gt;")
  })
})

describe("coloredSeat", () => {
  it.each([["peace", "red"], ["sheriff", "yellow"], ["don", "black"], ["mafia", "black"]])("puts a %s on %s", (role, color) => {
    expect(coloredSeat(4, role)).toBe(`<span class="lp-sn lp-sn--${color}">4</span>`)
  })

  it("leaves a seat without a role as plain text", () => {
    expect(coloredSeat(4, null)).toBe("4")
  })
})

describe("stageLabel", () => {
  it.each([
    ["deal", 0, "Договорка"], ["night", 0, "Ночь 1"], ["night", 2, "Ночь 3"], ["day", 0, "Нулевой круг"], ["day", 2, "День <2>"]
  ])("names the %s of day %i %s", (phase, day, label) => {
    expect(stageLabel({ phase, day_number: day }, texts)).toBe(label)
  })
})

describe("byStage", () => {
  const events = [
    { id: 1, phase: "day", day_number: 0 }, { id: 2, phase: "day", day_number: 0 },
    { id: 3, phase: "night", day_number: 0 }, { id: 4, phase: "day", day_number: 1 }, { id: 5, phase: "day", day_number: 1 }
  ]
  const entry = (event) => `[${event.id}]`

  it("heads every stage once, where it starts, escaped", () => {
    expect(byStage(events, texts, entry)).toBe(
      '<h4 class="lp-stage">Нулевой круг</h4>[1][2]<h4 class="lp-stage">Ночь 1</h4>[3]<h4 class="lp-stage">День &lt;1&gt;</h4>[4][5]'
    )
  })

  it("renders nothing without events", () => {
    expect(byStage([], texts, entry)).toBe("")
  })
})
