import { describe, expect, it } from "vitest"
import { renderGameSummary, renderPlayerSummary } from "../../../app/javascript/live_protocol/summary_view.js"

// Every text reads as its own key, except the ones with placeholders.
const OVERRIDES = { summary: { left: "%{how} @ %{when}" }, strip: { zero: "zero", day: "day %{number}", night: "night %{number}" } }
const texts = new Proxy({}, { get: (_target, name) => new Proxy({}, { get: (_t, inner) => OVERRIDES[name]?.[inner] ?? `${String(name)}.${String(inner)}` }) })

const red = (seat) => ({ seat, role: "peace" })
const black = (seat) => ({ seat, role: "mafia" })
const yellow = (seat) => ({ seat, role: "sheriff" })
const sn = (seat, color) => `<span class="lp-sn lp-sn--${color}">${seat}</span>`
const line = (label, body) => `<div class="lp-line"><b>${label}</b> ${body}</div>`
const note = (text) => `<span class="lp-note">${text}</span>`

const player = {
  seat: 3,
  name: "<i>Три</i>",
  role: "mafia",
  outcome: "lose",
  left: { seat: 3, role: "mafia", name: "Три", reason: "removed", sanction: "foul", phase: "day", day_number: 2 },
  will: { sheriff: [yellow(2)], wheel: [], red: [red(5), red(6)], black: [], plan: "<b>план</b>" },
  days: [
    { day: 0, made: [{ kind: "suspect", items: [{ seats: [black(4)] }] }], received: [] },
    {
      day: 1,
      made: [
        { kind: "vote", items: [{ seats: [red(5)], round: "main", auto: false }, { seats: [red(5), black(4)], round: "lift", auto: true }] },
        { kind: "claim", items: [{ seats: [], claim: "don" }] }
      ],
      received: [
        { kind: "shown_check", items: [{ seats: [yellow(2)], result: "black" }] },
        { kind: "will", items: [{ seats: [red(7)], part: "black" }] }
      ]
    }
  ]
}

describe("renderPlayerSummary", () => {
  const html = renderPlayerSummary(player, texts)

  it("heads with the seat on its role colour and the escaped name", () => {
    expect(html).toContain(`${sn(3, "black")} <b>&lt;i&gt;Три&lt;/i&gt;</b>`)
  })

  it("shows the role and the outcome", () => {
    expect(html).toContain('<span class="lp-role lp-role--mafia" data-role="mafia">roles.mafia</span> <span>filter.outcome_lose</span>')
  })

  it("leaves the outcome out while the game goes on", () => {
    expect(renderPlayerSummary({ ...player, outcome: null }, texts)).toContain('data-role="mafia">roles.mafia</span></div>')
  })

  it("tells how and when the player left, with the sanction", () => {
    expect(html).toContain(line("summary.departure", "out.removed summary.sanction_foul @ day 2"))
  })

  it("tells the night of a shot", () => {
    const shot = { ...player, left: { ...player.left, reason: "killed", sanction: null, phase: "night", day_number: 0 } }

    expect(renderPlayerSummary(shot, texts)).toContain(line("summary.departure", "out.killed @ night 1"))
  })

  it("says the player stayed to the end", () => {
    expect(renderPlayerSummary({ ...player, left: null }, texts)).toContain(line("summary.departure", "summary.stayed"))
  })

  it("puts the will on its own card", () => {
    expect(html).toContain(`<div class="lp-card"><h3>summary.will</h3>${line("leaving.sheriff", sn(2, "yellow"))}${line("leaving.red", `${sn(5, "red")}, ${sn(6, "red")}`)}${line("leaving.plan", "&lt;b&gt;план&lt;/b&gt;")}</div>`)
  })

  it("leaves out the text of a will without one", () => {
    expect(renderPlayerSummary({ ...player, will: { ...player.will, plan: "" } }, texts)).not.toContain("leaving.plan")
  })

  it("has no will card without a will", () => {
    expect(renderPlayerSummary({ ...player, will: null }, texts)).toContain(`${line("summary.departure", "out.removed summary.sanction_foul @ day 2")}<div class="lp-group"><h3>summary.made_title</h3>`)
  })

  it("sets the zero circle apart", () => {
    expect(html.match(/<h4 class="lp-stage lp-stage--zero">zero<\/h4>/g)).toHaveLength(1)
  })

  it("heads every day that has moves", () => {
    expect(html.match(/<h4 class="lp-stage">day 1<\/h4>/g)).toHaveLength(2)
  })

  it("lists the zero circle marks", () => {
    expect(html).toContain(`<h3>summary.made_title</h3><h4 class="lp-stage lp-stage--zero">zero</h4>${line("summary.made_suspect", sn(4, "black"))}<h4 class="lp-stage">day 1</h4>`)
  })

  it("lists the votes with their rounds and marks the one not cast", () => {
    expect(html).toContain(line("summary.made_vote", `${sn(5, "red")} ${note("sheet.round_main")}; ${sn(5, "red")}, ${sn(4, "black")} ${note("sheet.round_lift")} ${note("summary.auto")}`))
  })

  it("lists a claim by its role", () => {
    expect(html).toContain(line("summary.made_claim", note("log.claim_don")))
  })

  it("lists what was aimed at the player under its own title", () => {
    expect(html).toContain(`<h3>summary.received_title</h3><h4 class="lp-stage">day 1</h4>${line("summary.received_shown_check", `${sn(2, "yellow")} ${note("sheet.check_black")}`)}${line("summary.received_will", `${sn(7, "red")} ${note("leaving.black")}`)}`)
  })

  it("says so when a side is empty", () => {
    const quiet = renderPlayerSummary({ ...player, days: [] }, texts)

    expect([quiet.includes("<h3>summary.made_title</h3>sheet.nothing"), quiet.includes("<h3>summary.received_title</h3>sheet.nothing")]).toEqual([true, true])
  })

  it("marks the summary with its seat", () => {
    expect(html).toContain('data-summary-seat="3"')
  })
})

describe("renderGameSummary", () => {
  const game = {
    result: "draw",
    departures: [
      { seat: 6, role: "peace", name: "<Шесть>", reason: "voted", sanction: null, phase: "day", day_number: 0 },
      { seat: 7, role: "peace", name: "Семь", reason: "killed", sanction: null, phase: "night", day_number: 0 }
    ],
    days: [{
      day: 0,
      nominations: [{ by: black(1), seat: red(5) }, { by: yellow(2), seat: red(6) }],
      rounds: [
        { round: "main", votes: [{ seats: [red(5)], voters: [black(1), yellow(2)] }, { seats: [red(6)], voters: [] }], outcome: "none", reason: "over_half" },
        { round: "repeat", votes: [{ seats: [red(5)], voters: [black(1)] }], outcome: "leave", reason: null },
        { round: "lift", votes: [{ seats: [red(5), red(6)], voters: [] }], outcome: null, reason: null }
      ]
    }, { day: 1, nominations: [{ by: yellow(2), seat: black(1) }], rounds: [] }]
  }
  const html = renderGameSummary(game, texts)

  it("lists who left, how and when", () => {
    expect(html).toContain(`<h3>summary.departures</h3><div class="lp-line">${sn(6, "red")} &lt;Шесть&gt;: out.voted @ zero</div><div class="lp-line">${sn(7, "red")} Семь: out.killed @ night 1</div></div>`)
  })

  it("lists the nominations of the day", () => {
    expect(html).toContain(`<h3>summary.days</h3><h4 class="lp-stage lp-stage--zero">zero</h4>${line("summary.nominations", `${sn(1, "black")} → ${sn(5, "red")}, ${sn(2, "yellow")} → ${sn(6, "red")}`)}`)
  })

  it("lists a round with its votes, outcome and reason", () => {
    expect(html).toContain(line("sheet.round_main", `${sn(5, "red")}: 2 (${sn(1, "black")}, ${sn(2, "yellow")}); ${sn(6, "red")}: 0 ${note("sheet.outcome_none: sheet.reason_over_half")}`))
  })

  it("puts the rounds one after another and the next day after them", () => {
    expect(html).toMatch(/sheet\.reason_over_half<\/span><\/div><div class="lp-line"><b>sheet\.round_repeat<\/b>.*: 0<\/div><h4 class="lp-stage">day 1<\/h4>/)
  })

  it("gives an outcome without a reason", () => {
    expect(html).toContain(line("sheet.round_repeat", `${sn(5, "red")}: 1 (${sn(1, "black")}) ${note("sheet.outcome_leave")}`))
  })

  it("leaves the outcome of an open round out", () => {
    expect(html).toContain(line("sheet.round_lift", `${sn(5, "red")}, ${sn(6, "red")}: 0`))
  })

  it("says so when nobody left and nothing was voted", () => {
    const quiet = renderGameSummary({ result: null, departures: [], days: [] }, texts)

    expect([quiet.includes("<h3>summary.departures</h3>sheet.nothing"), quiet.includes("<h3>summary.days</h3>sheet.nothing")]).toEqual([true, true])
  })
})
