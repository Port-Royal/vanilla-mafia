import { describe, expect, it } from "vitest"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"
import { renderReview, renderReviewBody } from "../../../app/javascript/live_protocol/review_log.js"

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: seat === 7 ? "<b>Зло</b>" : `И${seat}`, role_code: null }))
const texts = new Proxy({}, { get: (_target, name) => new Proxy({}, { get: (_t, inner) => `${String(name)}.${String(inner)}` }) })

function stateAfter(actions, seated = players) {
  const events = []
  actions.forEach((action) => {
    const { events: produced, error } = decide(replay(seated, events), action)
    expect(error).toBeNull()
    events.push(...produced)
  })
  return replay(seated, events)
}

const parse = (html) => {
  const root = document.createElement("div")
  root.innerHTML = html
  return root
}
const kindOf = (entry) => entry.textContent.match(/log\.kind_(\w+)/)[1]
const hits = (html) => [...parse(html).querySelectorAll(".lp-entry--hit")].map(kindOf)

// Seat 1 is the don, 3 and 4 the mafia, 2 the sheriff. Seat 9 claims the sheriff on the zero circle and
// shows a check of seat 6; the night kills seat 5, who names 9 and 2 in the will.
const start = [{ type: "finish_deal", mode: "static", seats: [5], text: "план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
const zero = [
  { type: "suspect", seats: [4] },
  { type: "claim", actor: 9, role: "sheriff" },
  { type: "shown_check", actor: 9, checks: [{ seat: 6, result: "red" }] }
]
const night = [{ type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check", seats: [2] }, { type: "sheriff_check", seats: [1] }]
const leaving = [{ type: "best_move", seats: [8, 7, 3] }, { type: "will", sheriff: 9, red: [2] }]
const played = [...start, ...zero, ...night, ...leaving]
const game = stateAfter([...played, { type: "finish_game", result: "draw" }])

describe("renderReview", () => {
  const root = parse(renderReview(game, texts))
  const options = [...root.querySelectorAll("select option")]

  it("labels the player picker", () => {
    expect(root.querySelector("label").textContent).toContain("review.pick")
  })

  it("starts the picker with nobody chosen", () => {
    expect([options[0].value, options[0].textContent, root.querySelector("select").value]).toEqual(["", "review.nobody", ""])
  })

  it("offers every seated player by seat, with the name escaped", () => {
    expect(options.slice(1).map((option) => [option.value, option.textContent])).toEqual(
      players.map(({ seat, name }) => [String(seat), `${seat}. ${name}`])
    )
  })

  it("leaves an empty seat out of the picker", () => {
    const nine = players.filter((player) => player.seat !== 10)
    const select = parse(renderReview(stateAfter(start, nine), texts)).querySelector("select")

    expect([...select.options].map((option) => option.value)).toEqual(["", "1", "2", "3", "4", "5", "6", "7", "8", "9"])
  })

  it("shows the log with nothing highlighted under the picker", () => {
    const body = root.querySelector(".lp-review-body")

    expect([body.querySelectorAll(".lp-entry").length, body.querySelectorAll(".lp-entry--hit").length]).toEqual([game.log.length, 0])
  })
})

describe("renderReviewBody", () => {
  it("shows every record of the game once, in order", () => {
    const entries = [...parse(renderReviewBody(game, texts, null)).querySelectorAll(".lp-entry")]

    expect(entries.map(kindOf)).toEqual(game.log.map((event) => event.kind))
  })

  it("heads the records by stage", () => {
    const headings = [...parse(renderReviewBody(game, texts, null)).querySelectorAll(".lp-log h4.lp-stage")]

    expect(headings.map((heading) => heading.textContent)).toEqual(["strip.deal", "strip.zero", "strip.night", "strip.day"])
  })

  it("is read-only", () => {
    const html = renderReviewBody(game, texts, 9)

    expect([html.includes("data-delete"), html.includes("lp-x")]).toEqual([false, false])
  })

  it("shows the roles and the night's secrets with no end of the game recorded", () => {
    const html = renderReviewBody(stateAfter(played), texts, null)

    expect([html.includes("log.kind_don_check"), html.includes("log.hidden"), html.includes("lp-sn--black")]).toEqual([true, false, true])
  })

  it("highlights nothing with nobody chosen", () => {
    expect(hits(renderReviewBody(game, texts, null))).toEqual([])
  })

  it("highlights a claim and a shown check by who made them, and a will that names the player", () => {
    expect(hits(renderReviewBody(game, texts, 9))).toEqual(["claim", "shown_check", "will"])
  })

  it("highlights the check shown on the player", () => {
    expect(hits(renderReviewBody(game, texts, 6))).toEqual(["shown_check"])
  })

  it("highlights the moves of the player and the moves aimed at them", () => {
    expect(hits(renderReviewBody(game, texts, 2))).toEqual(["don_check", "sheriff_check", "will"])
  })

  it("highlights the player leaving the game, the best move and the will", () => {
    expect(hits(renderReviewBody(game, texts, 5))).toEqual(["shot", "player_left", "best_move", "will"])
  })

  it("shows the game summary with nobody chosen", () => {
    const html = renderReviewBody(game, texts, null)

    expect([html.includes("summary.departures"), html.includes("data-summary-seat")]).toEqual([true, false])
  })

  it("shows the chosen player's summary", () => {
    const html = renderReviewBody(game, texts, 9)

    expect([html.includes('data-summary-seat="9"'), html.includes("summary.departures")]).toEqual([true, false])
  })
})
