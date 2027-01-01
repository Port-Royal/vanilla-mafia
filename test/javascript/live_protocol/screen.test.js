import { describe, expect, it } from "vitest"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"
import { emptyUi } from "../../../app/javascript/live_protocol/console.js"
import { renderScreen, willPreview } from "../../../app/javascript/live_protocol/screen.js"

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: seat === 7 ? "<b>Зло</b>" : `И${seat}`, role_code: null }))
const texts = new Proxy({}, { get: (_target, name) => (name === "seats" ? "" : new Proxy({}, { get: (_t, inner) => `${String(name)}.${String(inner)}` })) })

// A will saved before its parts were stored is only text: { legacy: true } writes one like that.
function stateAfter(actions) {
  const events = []
  actions.forEach((action) => events.push(...decide(replay(players, events), action).events.map((event) => (action.legacy ? { ...event, metadata: {} } : event))))
  return replay(players, events)
}

const dayActions = [{ type: "finish_deal", mode: "static", seats: [5], text: "тайный план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
const roleBadges = (html) => (html.match(/data-role="[a-z]+"/g) || [])

describe("renderScreen", () => {
  it("has no role in the markup by day", () => {
    expect(roleBadges(renderScreen(stateAfter(dayActions), emptyUi(), texts))).toEqual([])
  })

  it("does not mention the role codes by day", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts)).not.toMatch(/"(don|sheriff|mafia)"/)
  })

  it("shows the roles while H is held", () => {
    expect(roleBadges(renderScreen(stateAfter(dayActions), { ...emptyUi(), reveal: true }, texts))).toContain('data-role="don"')
  })

  it("keeps the deal out of the log by day", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts)).not.toContain("тайный план")
  })

  it("keeps a check out of the log by day", () => {
    const html = renderScreen(stateAfter([...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check", seats: [2] }, { type: "sheriff_check" }, { type: "best_move" }, { type: "finish_leaving" }]), emptyUi(), texts)

    expect(html).not.toContain("log.kind_don_check")
  })

  it("shows the deal in the log while H is held", () => {
    expect(renderScreen(stateAfter(dayActions), { ...emptyUi(), reveal: true }, texts)).toContain("тайный план")
  })

  it("escapes player names", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts)).toContain("&lt;b&gt;Зло&lt;/b&gt;")
  })

  it("escapes what the judge typed", () => {
    const html = renderScreen(stateAfter([...dayActions, { type: "note", text: "<i>x</i>" }]), emptyUi(), texts)

    expect(html).toContain("&lt;i&gt;x&lt;/i&gt;")
  })

  it("labels every button with its key", () => {
    const html = renderScreen(stateAfter(dayActions), emptyUi(), texts)
    const buttons = html.match(/<button[^>]*data-code=[^>]*>/g)

    expect(buttons.length).toBeGreaterThan(5)
    expect(html.match(/class="lp-key"/g).length).toBeGreaterThanOrEqual(buttons.length)
  })

  it("renders all ten seats", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts).match(/data-seat="\d+"/g)).toHaveLength(10)
  })

  it.each([
    ["deal", []],
    ["roles", [{ type: "finish_deal" }]],
    ["speech", dayActions],
    ["night", [...dayActions, { type: "start_vote" }]],
    ["vote", [...dayActions, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }]],
    ["best move", [...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }]],
    ["leaving", [...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }]],
    ["finished", [...dayActions, { type: "finish_game", result: "draw" }]]
  ])("renders the %s stage", (_name, actions) => {
    expect(renderScreen(stateAfter(actions), emptyUi(), texts)).toContain('id="lp-work"')
  })

  it("marks the speaker", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts)).toMatch(/lp-seat--speaking[^>]*data-seat="1"/)
  })

  describe("in the leaving speech", () => {
    const state = () => stateAfter([...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }])
    const drafted = { ...emptyUi(), will: { text: "<b>план</b>", sheriff: 9, wheel: 8, red: [2, 3], black: [4] } }

    it("shows the will as it is put together", () => {
      expect(renderScreen(state(), drafted, texts))
        .toContain('id="lp-will-preview" class="lp-preview">leaving.red: 2, 3; leaving.black: 4; leaving.sheriff: 9; leaving.wheel: 8; leaving.plan: &lt;b&gt;план&lt;/b&gt;</div>')
    })

    it("keeps the typed text in the field", () => {
      expect(renderScreen(state(), drafted, texts)).toContain('id="lp-will" class="lp-input" value="&lt;b&gt;план&lt;/b&gt;"')
    })

    it.each([["KeyS", "S", "leaving.sheriff_key"], ["KeyW", "W", "leaving.wheel_key"], ["KeyR", "R", "leaving.red_key"], ["KeyM", "M", "leaving.black_key"], ["KeyT", "T", "leaving.text_key"]])("offers %s", (code, label, text) => {
      expect(renderScreen(state(), emptyUi(), texts)).toContain(`data-code="${code}" data-shift="false"><span class="lp-key">${label}</span>${text}</button>`)
    })

    it("does not offer a best move", () => {
      expect(renderScreen(state(), emptyUi(), texts)).not.toContain('data-code="KeyB"')
    })

    it("asks for the seats of a will part", () => {
      const ui = { ...emptyUi(), pending: { type: "will_red", mode: "multi", seats: [2], will: "red" } }

      expect(renderScreen(state(), ui, texts)).toContain("<b>pending.will_red</b><div class=\"lp-picks\">2</div>")
    })

    it("offers Enter to save the seats of a will part", () => {
      const ui = { ...emptyUi(), pending: { type: "will_red", mode: "multi", seats: [2], will: "red" } }

      expect(renderScreen(state(), ui, texts)).toContain('<small>pending.multi_hint</small><div class="lp-actions"><button type="button" class="lp-act" data-code="Enter"')
    })
  })

  describe("the best move", () => {
    const zeroVote = [
      ...dayActions, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] },
      { type: "next_speaker" }, { type: "nominate", seats: [7] }, { type: "start_vote" }, { type: "vote_for", seats: [1, 2, 3, 4, 7] }
    ]

    it("warns of no points for the first-night victim after 2 departures in the zero circle", () => {
      const html = renderScreen(stateAfter([...zeroVote, { type: "remove_player", seats: [10] }, { type: "vote_for", seats: [] }, { type: "best_move" }, { type: "finish_leaving" }, { type: "shoot", seats: [9] }, { type: "don_check" }, { type: "sheriff_check" }]), emptyUi(), texts)

      expect(html).toContain("best.no_points")
    })

    it("does not warn the first-night victim after 1 departure in the zero circle", () => {
      const html = renderScreen(stateAfter([...dayActions, { type: "remove_player", seats: [10] }, { type: "start_vote" }, { type: "shoot", seats: [9] }, { type: "don_check" }, { type: "sheriff_check" }]), emptyUi(), texts)

      expect([html.includes("best.eyebrow"), html.includes("best.no_points")]).toEqual([true, false])
    })

    it("does not warn of no points by day after 2 departures in the zero circle", () => {
      const html = renderScreen(stateAfter([...zeroVote, { type: "remove_player", seats: [10] }, { type: "vote_for", seats: [] }]), emptyUi(), texts)

      expect(html).toMatch(/best\.eyebrow<\/div><p class="lp-headline">.*<\/p><\/div>\s*<div class="lp-prompt">/)
    })
  })

  it("warns that a vote is cancelled", () => {
    const html = renderScreen(stateAfter([...dayActions, { type: "remove_player", seats: [9] }]), emptyUi(), texts)

    expect(html).toContain("speech.no_vote")
  })
})

describe("the vote", () => {
  const voteTexts = new Proxy({}, {
    get: (_target, name) => (name === "vote" ? new Proxy({}, { get: (_t, inner) => (inner === "not_voted" ? "NV %{seats}" : `vote.${String(inner)}`) }) : texts[name])
  })
  const candidates = [{ type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "next_speaker" }, { type: "nominate", seats: [7] }]
  const voting = (...actions) => stateAfter([...dayActions, ...candidates, { type: "start_vote" }, ...actions])
  const notVoted = (html) => /<div class="lp-not-voted">([^<]*)<\/div>/.exec(html)?.[1]

  it("lists everybody before the first vote", () => {
    expect(notVoted(renderScreen(voting(), emptyUi(), voteTexts))).toBe("NV 1, 2, 3, 4, 5, 6, 7, 8, 9, 10")
  })

  it("leaves out the players who voted", () => {
    expect(notVoted(renderScreen(voting({ type: "vote_for", seats: [1, 2, 3] }), emptyUi(), voteTexts))).toBe("NV 4, 5, 6, 7, 8, 9, 10")
  })

  it("leaves out the players marked now", () => {
    expect(notVoted(renderScreen(voting(), { ...emptyUi(), marks: [2, 4] }, voteTexts))).toBe("NV 1, 3, 5, 6, 7, 8, 9, 10")
  })

  it("leaves out the players who left the table", () => {
    const state = voting({ type: "vote_for", seats: [1, 2, 3, 4, 5, 6] }, { type: "remove_player", seats: [10] })

    expect(notVoted(renderScreen(state, emptyUi(), voteTexts))).toBe("NV 7, 8, 9")
  })

  it("shows nothing once everybody is marked", () => {
    expect(renderScreen(voting(), { ...emptyUi(), marks: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] }, voteTexts)).not.toContain("lp-not-voted")
  })
})

describe("seat numbers in the side panel", () => {
  const badge = (seat, color) => `<span class="lp-sn lp-sn--${color}">${seat}</span>`
  const revealed = { ...emptyUi(), reveal: true }
  const nominated = () => stateAfter([...dayActions, { type: "nominate", seats: [5] }, { type: "suspect", seats: [2] }])
  const leaving = [...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }]
  const willed = () => stateAfter([...leaving, { type: "will", text: "2ш 3ч 6к план", legacy: true }])

  it("are plain text while the roles are hidden", () => {
    expect(renderScreen(nominated(), emptyUi(), texts)).not.toContain("lp-sn")
  })

  it("put the actor on the black background of the don", () => {
    expect(renderScreen(nominated(), revealed, texts)).toContain(`<span class="lp-a">${badge(1, "black")}</span>`)
  })

  it("put a peaceful target on the red background", () => {
    expect(renderScreen(nominated(), revealed, texts)).toContain(`log.kind_nominate ${badge(5, "red")}`)
  })

  it("put the sheriff on the yellow background", () => {
    expect(renderScreen(nominated(), revealed, texts)).toContain(`log.kind_suspect ${badge(2, "yellow")}`)
  })

  it("colour the seats of a will in the log", () => {
    expect(renderScreen(willed(), revealed, texts)).toContain(`leaving.black: ${badge(3, "black")}; leaving.sheriff: ${badge(2, "yellow")}`)
  })

  it("keep a will plain while the roles are hidden", () => {
    expect(renderScreen(willed(), emptyUi(), texts)).toContain("leaving.red: 6; leaving.black: 3; leaving.sheriff: 2; leaving.plan: план")
  })

  it("still escape the plan of a will", () => {
    expect(renderScreen(stateAfter([...leaving, { type: "will", text: "2ш <i>x</i>", legacy: true }]), revealed, texts)).toContain("&lt;i&gt;x&lt;/i&gt;")
  })

  it("colour the seats on the sheet", () => {
    expect(renderScreen(willed(), { ...revealed, tab: "sheet" }, texts)).toContain(`<td>${badge(5, "red")}</td>`)
  })

  it("colour the voters on the sheet", () => {
    const voted = stateAfter([...dayActions, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }, { type: "vote_for", seats: [1, 2] }])

    expect(renderScreen(voted, { ...revealed, tab: "sheet" }, texts)).toContain(`<td>${badge(1, "black")}, ${badge(2, "yellow")}</td>`)
  })

  it("keep the sheet plain while the roles are hidden", () => {
    expect(renderScreen(willed(), { ...emptyUi(), tab: "sheet" }, texts)).not.toContain("lp-sn")
  })
})

describe("the sheet", () => {
  const TEMPLATES = { "sheet.claimed_sheriff": "шериф %{seat}", "strip.night": "Н%{number}", "strip.day": "Д%{number}" }
  const sheetTexts = new Proxy({}, {
    get: (_target, name) => (name === "seats" ? "" : new Proxy({}, { get: (_t, inner) => TEMPLATES[`${String(name)}.${String(inner)}`] ?? `${String(name)}.${String(inner)}` }))
  })
  const badge = (seat, color) => `<span class="lp-sn lp-sn--${color}">${seat}</span>`
  const start = (deal = {}) => [{ type: "finish_deal", ...deal }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
  const sheetOf = (actions, ui = { ...emptyUi(), reveal: true }) => renderScreen(stateAfter(actions), { ...ui, tab: "sheet" }, sheetTexts)
  const missAll = [{ type: "miss_shot", seats: [7] }, { type: "miss_shot", miss: "no_shot" }, { type: "miss_shot", miss: "tactical" }]
  const leaving = [...start(), { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check", seats: [2] }, { type: "sheriff_check" }]

  it("lists the deal with the claimed sheriff on his colour", () => {
    expect(sheetOf(start({ mode: "static", seats: [5], text: "<план>" }))).toContain(`<h4>sheet.deal</h4>deal.static; шериф ${badge(5, "red")}; &lt;план&gt;</div>`)
  })

  it("says the deal was empty", () => {
    expect(sheetOf(start())).toContain("<h4>sheet.deal</h4>sheet.nothing</div>")
  })

  it("hides the deal by day", () => {
    expect(sheetOf(start({ mode: "static" }), emptyUi())).toContain("<h4>sheet.deal</h4>log.hidden</div>")
  })

  it("lists the misses with the shooters on their colours", () => {
    expect(sheetOf([...start(), { type: "start_vote" }, ...missAll])).toContain(
      `<div>Н1: ${badge(1, "black")} → ${badge(7, "red")}</div><div>Н1: ${badge(3, "black")} → night.no_shot</div><div>Н1: ${badge(4, "black")} → night.tactical</div>`
    )
  })

  it("lists the shots on their colours", () => {
    expect(sheetOf(leaving)).toContain(`<h4>sheet.shots</h4><table><tr><td>${badge(5, "red")}</td></tr></table></div>`)
  })

  it("lists the checks with the checked seat on its colour", () => {
    expect(sheetOf(leaving)).toContain(
      `<h4>sheet.checks</h4><table><tr><td>sheet.night</td><td>sheet.don</td><td>sheet.sheriff</td></tr><tr><td>1</td><td>${badge(2, "yellow")} sheet.check_sheriff</td><td>—</td></tr></table></div>`
    )
  })

  it("says there were no checks yet", () => {
    expect(sheetOf(start())).toContain("<h4>sheet.checks</h4>sheet.nothing</div>")
  })

  it("hides the checks by day", () => {
    expect(sheetOf(start(), emptyUi())).toContain("<h4>sheet.checks</h4>log.hidden</div>")
  })

  it("lists a round of the zero day with its outcome", () => {
    const html = sheetOf([...start(), { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }, { type: "vote_for", seats: [1, 2, 3, 4, 7, 8] }])

    expect(html).toContain(`<h4>strip.zero, sheet.round_main</h4><table><tr><td>sheet.candidate</td><td>sheet.count</td><td>sheet.voters</td></tr><tr><td>${badge(5, "red")}</td><td>6</td>`)
    expect(html).toContain("</table><div>sheet.outcome_leave</div></div>")
  })

  it("names why nobody left", () => {
    const shares = [[1, 2], [3, 4], [5, 6], [7, 8]].map((seats) => ({ type: "vote_for", seats }))
    const nominations = [1, 2, 3, 4, 5].flatMap((seat, index) => [{ type: "set_speaker", seats: [index + 1] }, { type: "nominate", seats: [seat] }])

    expect(sheetOf([...start(), ...nominations, { type: "start_vote" }, ...shares, ...shares])).toContain("<div>sheet.outcome_none: sheet.reason_five_or_ten_zero</div>")
  })

  it("leaves the outcome out of a round in progress", () => {
    const html = sheetOf([...start(), { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "next_speaker" }, { type: "nominate", seats: [7] }, { type: "start_vote" }, { type: "vote_for", seats: [1] }])

    expect(html).toContain(`<tr><td>${badge(5, "red")}</td><td>1</td><td>${badge(1, "black")}</td></tr></table></div>`)
  })

  it("titles a round of a later day by its number", () => {
    const later = [...start(), { type: "start_vote" }, ...missAll, { type: "don_check" }, { type: "sheriff_check" }, { type: "nominate", seats: [5] }, { type: "start_vote" }]

    expect(sheetOf(later)).toContain("<h4>Д1, sheet.round_main</h4>")
  })

  it("lists a will and a best move on their colours", () => {
    expect(sheetOf([...leaving, { type: "best_move", seats: [1, 2, 3] }, { type: "will", text: "4ч", legacy: true }])).toContain(
      `<h4>sheet.wills</h4><div><b>${badge(5, "red")}</b> leaving.black: ${badge(4, "black")}</div><div><b>${badge(5, "red")}</b> ${badge(1, "black")}, ${badge(2, "yellow")}, ${badge(3, "black")}</div></div>`
    )
  })

  it("marks a best move with no points", () => {
    const twoGone = [...start(), { type: "remove_player", seats: [9] }, { type: "remove_player", seats: [10] }, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move", seats: [1, 3, 4] }]

    expect(sheetOf(twoGone)).toContain(`${badge(4, "black")} (sheet.no_points)</div>`)
  })

  it("puts one will and one best move after another", () => {
    const html = sheetOf([
      ...start(), { type: "nominate", seats: [6] }, { type: "next_speaker" }, { type: "nominate", seats: [7] }, { type: "start_vote" },
      { type: "vote_for", seats: [1, 2, 3, 4, 5, 8] }, { type: "best_move", seats: [7, 8, 9] }, { type: "will", text: "3ч", legacy: true }, { type: "finish_leaving" },
      { type: "shoot", seats: [5] }, { type: "don_check", seats: [2] }, { type: "sheriff_check" }, { type: "best_move", seats: [1, 2, 3] }, { type: "will", text: "4ч", legacy: true }
    ])

    expect(html).toContain(`${badge(3, "black")}</div><div><b>${badge(5, "red")}</b> leaving.black: ${badge(4, "black")}</div><div><b>`)
    expect(html).toContain(`${badge(9, "red")}</div><div><b>${badge(5, "red")}</b> ${badge(1, "black")}`)
  })

  it("puts one round after another", () => {
    const tied = [...start(), { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }, { type: "vote_for", seats: [1, 2, 3, 4, 7] }, { type: "vote_for", seats: [1] }]

    expect(sheetOf(tied)).toContain("<div>sheet.outcome_repeat</div></div><div><h4>strip.zero, sheet.round_repeat</h4>")
  })

  it("adds nothing after the shots while the misses are hidden", () => {
    expect(sheetOf(leaving, emptyUi())).toContain(`<h4>sheet.shots</h4><table><tr><td>5</td></tr></table></div>`)
  })

  it("adds nothing between the deal and the shots without the hint", () => {
    expect(sheetOf(start())).toMatch(/<h4>sheet.deal<\/h4>sheet.nothing<\/div>\s*<div><h4>sheet.shots/)
  })

  it("lists the parts of a structured will on their colours", () => {
    expect(sheetOf([...leaving, { type: "best_move" }, { type: "will", sheriff: 2, wheel: 3 }])).toContain(
      `<h4>sheet.wills</h4><div><b>${badge(5, "red")}</b> leaving.sheriff: ${badge(2, "yellow")}; leaving.wheel: ${badge(3, "black")}</div></div>`
    )
  })

  it("says there are no wills", () => {
    expect(sheetOf(start())).toContain("<h4>sheet.wills</h4>sheet.nothing</div>")
  })

  it("gives the sheriff bonus hint", () => {
    expect(sheetOf([...start({ mode: "dynamic" }), { type: "start_vote" }, { type: "shoot", seats: [2] }])).toContain('<div class="lp-good">sheet.sheriff_bonus</div>')
  })

  it("gives no hint otherwise", () => {
    expect(sheetOf(start())).not.toContain("lp-good")
  })
})

describe("the log entries", () => {
  const revealed = { ...emptyUi(), reveal: true }
  const entryOf = (state, ui = revealed) => renderScreen(state, ui, texts)

  it("join only the parts an entry has", () => {
    expect(entryOf(stateAfter(dayActions))).toContain('<span class="lp-a"></span><span>log.kind_roles</span>')
  })

  it("hide the actor of a secret entry by day", () => {
    const night = stateAfter([...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check", seats: [2] }, { type: "sheriff_check" }])

    expect(entryOf(night, emptyUi())).toContain('<span class="lp-a"></span><span>log.hidden</span>')
  })

  it("list only the sheriff of a will that names nobody else", () => {
    const willed = stateAfter([...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }, { type: "will", text: "2ш", legacy: true }])

    expect(entryOf(willed)).toContain('<span>log.kind_will leaving.sheriff: <span class="lp-sn lp-sn--yellow">2</span></span>')
  })

  it("keep the text of a note as written", () => {
    expect(entryOf(stateAfter([...dayActions, { type: "note", text: "2ш план" }]), emptyUi())).toContain("<span>log.kind_note 2ш план</span>")
  })

  it("list the parts of a structured will", () => {
    const willed = stateAfter([...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" },
      { type: "will", text: "2ш <i>x</i>", sheriff: 9, wheel: 8, red: [2], black: [3] }])

    expect(entryOf(willed, emptyUi())).toContain("<span>log.kind_will leaving.red: 2; leaving.black: 3; leaving.sheriff: 9; leaving.wheel: 8; leaving.plan: 2ш &lt;i&gt;x&lt;/i&gt;</span>")
  })

  it("keep a seat with nobody in it plain", () => {
    const willed = stateAfter([...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }, { type: "will", text: "10к", legacy: true }])
    willed.players[10] = undefined

    expect(entryOf(willed)).toContain("<span>log.kind_will leaving.red: 10</span>")
  })
})

describe("moves by another player on the speech", () => {
  const speechTexts = new Proxy({}, {
    get: (_target, name) => (name === "log" ? new Proxy({}, { get: (_t, inner) => (inner === "on_speech" ? "(на речи %{seat})" : `log.${String(inner)}`) }) : texts[name])
  })
  const moves = stateAfter([...dayActions, { type: "claim", actor: 9, role: "sheriff" }, { type: "shown_check", actor: 9, checks: [{ seat: 5, result: "red" }, { seat: 3, result: "black" }] },
    { type: "check_request", actor: 2, seats: [7] }, { type: "claim", role: "don" }])
  const html = renderScreen(moves, emptyUi(), speechTexts)

  it("log a claim with its role and the speech", () => {
    expect(html).toContain('<span class="lp-a">9</span><span>log.kind_claim log.claim_sheriff (на речи 1)</span>')
  })

  it("log each shown check with its result", () => {
    expect(html).toContain("<span>log.kind_shown_check 5 sheet.check_red (на речи 1)</span>")
  })

  it("log a check request by another player", () => {
    expect(html).toContain('<span class="lp-a">2</span><span>log.kind_check_request 7 (на речи 1)</span>')
  })

  it("leave the speech out of the speaker's own move", () => {
    expect(html).toContain('<span class="lp-a">1</span><span>log.kind_claim log.claim_don</span>')
  })

  it("colour the speech seat while the roles are shown", () => {
    expect(renderScreen(moves, { ...emptyUi(), reveal: true }, speechTexts)).toContain('(на речи <span class="lp-sn lp-sn--black">1</span>)')
  })
})

describe("the speech moves", () => {
  const speech = () => stateAfter(dayActions)

  it.each(["KeyA", "KeyO", "KeyP"])("offer %s", (code) => {
    expect(renderScreen(speech(), emptyUi(), texts)).toContain(`data-code="${code}"`)
  })

  it("show the chosen actor", () => {
    expect(renderScreen(speech(), { ...emptyUi(), actor: 9 }, texts)).toContain('<b>speech.actor</b> <span class="lp-num">9</span> И9')
  })

  it("show no actor until one is chosen", () => {
    expect(renderScreen(speech(), emptyUi(), texts)).toMatch(/lp-headline">[^<]*<span class="lp-num">1<\/span> И1<\/p><\/div>\s*<div class="lp-actions">/)
  })

  it.each([["KeyA", "A", "actions.actor"], ["KeyO", "O", "actions.claim"], ["KeyP", "P", "actions.shown_check"]])("label %s", (code, label, text) => {
    expect(renderScreen(speech(), emptyUi(), texts)).toContain(`data-code="${code}" data-shift="false"><span class="lp-key">${label}</span>${text}`)
  })

  it("light up A while an actor is chosen", () => {
    expect(renderScreen(speech(), { ...emptyUi(), actor: 9 }, texts)).toContain('class="lp-act lp-act--on" data-code="KeyA"')
  })

  it("leave A dark with no actor", () => {
    expect(renderScreen(speech(), emptyUi(), texts)).toContain('class="lp-act" data-code="KeyA"')
  })

  it("list the shown checks alone when no seat waits", () => {
    const ui = { ...emptyUi(), pending: { type: "shown_check", mode: "checks", seats: [5], checks: [{ seat: 5, result: "red" }], seat: null } }

    expect(renderScreen(speech(), ui, texts)).toContain('<div class="lp-picks">5 sheet.check_red</div>')
  })

  it("ask for the actor", () => {
    const ui = { ...emptyUi(), pending: { type: "actor", mode: "actor", seats: [] } }

    expect(renderScreen(speech(), ui, texts)).toContain("<b>pending.actor</b><div class=\"lp-picks\">…</div><small>pending.actor_hint</small>")
  })

  it("list the shown checks and the seat waiting for a result", () => {
    const ui = { ...emptyUi(), pending: { type: "shown_check", mode: "checks", seats: [5, 3], checks: [{ seat: 5, result: "red" }], seat: 3 } }

    expect(renderScreen(speech(), ui, texts)).toContain('<div class="lp-picks">5 sheet.check_red, 3 …</div><small>pending.checks_hint</small>')
  })
})

describe("the roles prompt", () => {
  it("ends with its hint", () => {
    expect(renderScreen(stateAfter([dayActions[0]]), emptyUi(), texts)).toContain("<small>roles.hint</small></div>")
  })
})

describe("a speech move being typed", () => {
  const speech = () => stateAfter(dayActions)
  const typing = (pending, extra = {}) => renderScreen(speech(), { ...emptyUi(), pending: { seats: [], ...pending }, ...extra }, texts)
  const actButton = (code, label, text) => `data-code="${code}" data-shift="false"><span class="lp-key">${label}</span>${text}</button>`

  it("names the speaker as its player", () => {
    expect(typing({ type: "suspect", mode: "multi" })).toContain('<b>pending.suspect</b><span class="lp-by">pending.by <span class="lp-num">1</span> И1</span>')
  })

  it("names the player chosen for it", () => {
    expect(typing({ type: "claim", mode: "role" }, { actor: 9 })).toContain('<span class="lp-by">pending.by <span class="lp-num">9</span> И9</span>')
  })

  it("does not name the chosen player twice", () => {
    expect(typing({ type: "claim", mode: "role" }, { actor: 9 })).not.toContain("speech.actor_hint")
  })

  it("asks for its player after A", () => {
    expect(typing({ type: "shown_check", mode: "checks", checks: [], seat: null, actorPick: true })).toContain('<span class="lp-by lp-by--pick">pending.by_pick</span>')
  })

  it("tells how to give it to another player", () => {
    expect(typing({ type: "red", mode: "multi" })).toContain("<small>pending.multi_hint</small><small>pending.by_hint</small>")
  })

  it("lights up A while it waits for its player", () => {
    expect(typing({ type: "red", mode: "multi", actorPick: true })).toContain('class="lp-act lp-act--on" data-code="KeyA"')
  })

  it("names no player for a nomination", () => {
    expect(typing({ type: "nominate", mode: "one" })).not.toContain("lp-by")
  })

  it("keeps the chosen player of the next move above a nomination", () => {
    expect(typing({ type: "nominate", mode: "one" }, { actor: 9 })).toContain("speech.actor_hint")
  })

  it.each([["KeyS", "S", "sheet.sheriff"], ["KeyD", "D", "sheet.don"]])("offers %s for a claim", (code, label, text) => {
    expect(typing({ type: "claim", mode: "role" })).toContain(actButton(code, label, text))
  })

  it.each([["KeyR", "R", "sheet.check_red"], ["KeyM", "M", "sheet.check_black"], ["KeyS", "S", "sheet.check_sheriff"], ["KeyN", "N", "sheet.check_not_sheriff"], ["Enter", "Enter", "pending.save"]])("offers %s for a shown check", (code, label, text) => {
    expect(typing({ type: "shown_check", mode: "checks", checks: [], seat: null })).toContain(actButton(code, label, text))
  })

  it("offers Enter for a list of seats", () => {
    expect(typing({ type: "team", mode: "multi" })).toContain(actButton("Enter", "Enter", "pending.save"))
  })

  it("offers no keys of its own for a nomination", () => {
    expect(typing({ type: "nominate", mode: "one" })).toContain(`<small>pending.one_hint</small><div class="lp-actions"><button type="button" class="lp-act" ${actButton("Escape", "Esc", "pending.cancel")}</div></div>`)
  })

  it("puts the keys of a claim side by side", () => {
    expect(typing({ type: "claim", mode: "role" })).toContain(`${actButton("KeyS", "S", "sheet.sheriff")}<button type="button" class="lp-act" ${actButton("KeyD", "D", "sheet.don")}<button`)
  })

  it.each([
    ["a claim", { type: "claim", mode: "role" }],
    ["a shown check", { type: "shown_check", mode: "checks", checks: [], seat: null }],
    ["a list", { type: "suspect", mode: "multi" }],
    ["the choice of the player", { type: "actor", mode: "actor" }],
    ["a note", { type: "note", mode: "text" }]
  ])("offers Esc to cancel %s", (_name, pending) => {
    expect(typing(pending)).toContain(actButton("Escape", "Esc", "pending.cancel"))
  })

  it("names the speaker once a claim is given back to them", () => {
    expect(typing({ type: "claim", mode: "role" })).toContain('<span class="lp-by">pending.by <span class="lp-num">1</span> И1</span>')
  })

  it.each(["KeyS", "KeyR", "KeyT", "KeyC", "KeyN", "KeyM", "KeyO", "KeyP", "Space", "KeyV", "KeyF", "KeyG", "KeyX"])("locks the %s button of the speech while a move is typed", (code) => {
    expect(typing({ type: "claim", mode: "role" })).toContain(`data-code="${code}" data-shift="false" disabled>`)
  })

  it("locks the draw while a move is typed", () => {
    expect(typing({ type: "claim", mode: "role" })).toContain('data-code="KeyD" data-shift="true" disabled><span class="lp-key">⇧D</span>actions.draw')
  })

  it("leaves A open while a move is typed", () => {
    expect(typing({ type: "claim", mode: "role" })).toContain('data-code="KeyA" data-shift="false">')
  })

  it("locks the end of the game while a move is typed", () => {
    const won = stateAfter([...dayActions, { type: "remove_player", seats: [3] }, { type: "remove_player", seats: [4] }, { type: "remove_player", seats: [1] }])

    expect(renderScreen(won, { ...emptyUi(), pending: { type: "claim", mode: "role", seats: [] } }, texts)).toContain('class="lp-act lp-act--big" data-code="KeyQ" data-shift="false" disabled><span class="lp-key">Q</span>actions.finish')
  })

  it("keeps Space the big button of the speech", () => {
    expect(typing({ type: "claim", mode: "role" })).toContain(`class="lp-act lp-act--big" ${actButton("Space", "Space", "speech.next").replace('data-shift="false"', 'data-shift="false" disabled')}`)
  })

  it("labels V while a move is typed", () => {
    expect(typing({ type: "claim", mode: "role" })).toContain('data-code="KeyV" data-shift="false" disabled><span class="lp-key">V</span>speech.to_vote')
  })

  it("leaves the sanctions and the draw of a vote open while a move is typed", () => {
    const vote = stateAfter([...dayActions, { type: "nominate", seats: [5] }, { type: "start_vote" }])

    expect(renderScreen(vote, { ...emptyUi(), pending: { type: "foul", mode: "one", seats: [] } }, texts)).not.toContain(" disabled>")
  })

  it("leaves the speech buttons open with no move typed", () => {
    expect(renderScreen(speech(), emptyUi(), texts)).not.toContain(" disabled>")
  })
})

describe("the will preview", () => {
  it("is plain text", () => {
    expect(willPreview({ ...emptyUi().will, text: "<i>план</i>", sheriff: 2 }, texts)).toBe("leaving.sheriff: 2; leaving.plan: <i>план</i>")
  })

  it("does not read seats out of the text", () => {
    expect(willPreview({ ...emptyUi().will, text: "2ш" }, texts)).toBe("leaving.plan: 2ш")
  })

  it("is empty for an empty will", () => {
    expect(willPreview(emptyUi().will, texts)).toBe("")
  })
})

describe("the connection status", () => {
  it.each(["saved", "saving", "offline", "rejected"])("shows %s", (status) => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts, "", status)).toContain(`connection.${status}`)
  })

  it("marks the problem states", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts, "", "offline")).toContain("lp-status--bad")
  })

  it("does not mark saved as a problem", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts, "", "saved")).not.toContain("lp-status--bad")
  })
})

describe("the tabs", () => {
  const checked = [...dayActions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check", seats: [2] }, { type: "sheriff_check", seats: [3] }, { type: "best_move" }, { type: "will", text: "<u>план</u>", legacy: true }, { type: "finish_leaving" }]

  it("offers both tabs", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts).match(/data-tab="/g)).toHaveLength(2)
  })

  it("names the scrolling panels after the seat list and the open tab", () => {
    expect(renderScreen(stateAfter(dayActions), { ...emptyUi(), tab: "sheet" }, texts).match(/data-scroll="[a-z]+"/g)).toEqual(['data-scroll="seats"', 'data-scroll="sheet"'])
  })

  it("shows the record by default", () => {
    expect(renderScreen(stateAfter(dayActions), emptyUi(), texts)).toContain('class="lp-log"')
  })

  it("shows the sheet when chosen", () => {
    expect(renderScreen(stateAfter(dayActions), { ...emptyUi(), tab: "sheet" }, texts)).toContain('class="lp-sheet"')
  })

  it("keeps secrets out of the sheet by day", () => {
    const html = renderScreen(stateAfter(checked), { ...emptyUi(), tab: "sheet" }, texts)

    expect([html.includes("тайный план"), html.includes("sheet.check_black")]).toEqual([false, false])
  })

  it("shows them while H is held", () => {
    const html = renderScreen(stateAfter(checked), { ...emptyUi(), tab: "sheet", reveal: true }, texts)

    expect([html.includes("тайный план"), html.includes("sheet.check_black")]).toEqual([true, true])
  })

  it("escapes a will in the sheet", () => {
    expect(renderScreen(stateAfter(checked), { ...emptyUi(), tab: "sheet" }, texts)).toContain("&lt;u&gt;план&lt;/u&gt;")
  })
})

describe("the log entries", () => {
  const html = renderScreen(stateAfter([...dayActions, { type: "suspect", seats: [4] }]), emptyUi(), texts)
  const entry = html.match(/<div class="lp-entry[^"]*">.*?<\/div>/g).at(-1)

  it("offer to delete each record", () => {
    expect(entry).toMatch(/<button type="button" class="lp-x" data-delete="[^"]*" aria-label="log\.delete">×<\/button><\/div>$/)
  })

  it("highlight nothing on the live screen", () => {
    expect(html).not.toContain("lp-entry--hit")
  })
})

describe("the player filter", () => {
  const over = [...dayActions, { type: "suspect", seats: [4] }, { type: "finish_game", result: "draw" }]

  it("shows the two blocks for the chosen player", () => {
    const html = renderScreen(stateAfter(over), { ...emptyUi(), filter: 4 }, texts)

    expect([html.includes("filter.actions"), html.includes("filter.received")]).toEqual([true, true])
  })

  it("shows the player's role and outcome", () => {
    const html = renderScreen(stateAfter(over), { ...emptyUi(), filter: 4 }, texts)

    expect([html.includes('data-role="mafia"'), html.includes("filter.outcome_draw")]).toEqual([true, true])
  })

  it("leaves out records about others", () => {
    const html = renderScreen(stateAfter([...over.slice(0, -1), { type: "note", text: "чужая заметка" }, over.at(-1)]), { ...emptyUi(), filter: 4 }, texts)

    expect(html).not.toContain("чужая заметка")
  })

  it("groups the records by stage", () => {
    expect(renderScreen(stateAfter(over), { ...emptyUi(), filter: 4 }, texts)).toContain("strip.zero")
  })

  it("says so when the player has no records", () => {
    const html = renderScreen(stateAfter(over), { ...emptyUi(), filter: 8 }, texts)

    expect(html.match(/<h3>filter\.(actions|received)<\/h3>sheet\.nothing<\/div>/g)).toHaveLength(2)
  })

  it("lists the records with nothing after the title when there are some", () => {
    expect(renderScreen(stateAfter(over), { ...emptyUi(), filter: 4 }, texts)).toContain('<h3>filter.received</h3><h4 class="lp-stage">')
  })

  it("shows the player's records under their stage", () => {
    expect(renderScreen(stateAfter(over), { ...emptyUi(), filter: 4 }, texts))
      .toMatch(/<h3>filter\.received<\/h3><h4 class="lp-stage">strip\.zero<\/h4><div class="lp-entry">.*?log\.kind_suspect/)
  })

  it("offers the filter hint on a finished screen without the summary texts", () => {
    const plain = new Proxy(texts, { get: (target, name) => (name === "summary" ? undefined : target[name]) })
    const html = renderScreen(stateAfter(over), emptyUi(), plain)

    expect([html.includes("filter.hint"), html.includes("lp-pick")]).toEqual([true, false])
  })
})

describe("the finished game", () => {
  const over = [...dayActions, { type: "suspect", seats: [4] }, { type: "finish_game", result: "draw" }]
  const finished = stateAfter(over)

  it("heads with the result", () => {
    expect(renderScreen(finished, emptyUi(), texts)).toContain('<div class="lp-eyebrow">finish.done</div><p class="lp-headline">results.draw</p>')
  })

  it("offers every player to pick, by the key of the seat", () => {
    const html = renderScreen(finished, emptyUi(), texts)

    expect([html.match(/class="lp-pick"/g).length, html.includes('data-code="Digit0"'), html.includes("summary.pick")]).toEqual([10, true, true])
  })

  it("puts the seats in the picker on their role colours", () => {
    expect(renderScreen(finished, emptyUi(), texts)).toContain('data-code="Digit1" data-shift="false"><span class="lp-sn lp-sn--black">1</span> <span class="lp-name">И1</span></button><button type="button" class="lp-pick" data-code="Digit2"')
  })

  it("marks the chosen player in the picker", () => {
    expect(renderScreen(finished, { ...emptyUi(), filter: 4 }, texts)).toContain('class="lp-pick lp-pick--on" data-code="Digit4"')
  })

  it("shows the game summary without a chosen player", () => {
    const html = renderScreen(finished, emptyUi(), texts)

    expect([html.includes("summary.departures"), html.includes("data-summary-seat")]).toEqual([true, false])
  })

  it("shows the chosen player's summary", () => {
    const html = renderScreen(finished, { ...emptyUi(), filter: 4 }, texts)

    expect([html.includes('data-summary-seat="4"'), html.includes("summary.received_suspect"), html.includes("summary.departures")]).toEqual([true, true, false])
  })

  it("keeps the chronology of the chosen player in the side panel", () => {
    expect(renderScreen(finished, { ...emptyUi(), filter: 4 }, texts)).toContain("filter.received")
  })

  it("says the chosen seat is empty", () => {
    const nine = players.filter((player) => player.seat !== 10)
    const events = []
    over.forEach((action) => events.push(...decide(replay(nine, events), action).events))
    const html = renderScreen(replay(nine, events), { ...emptyUi(), filter: 10 }, texts)

    expect([html.match(/filter\.empty_seat/g).length, html.match(/class="lp-pick"/g).length]).toEqual([2, 9])
  })
})

describe("the deal sheriff highlight", () => {
  const dealUi = { ...emptyUi(), deal: { mode: "static", sheriff: 10, text: "" } }
  const picked = (html) => {
    const root = document.createElement("div")
    root.innerHTML = html
    return [...root.querySelectorAll(".lp-seat--picked")].map((seat) => Number(seat.dataset.seat))
  }

  it("marks the chosen sheriff during the deal", () => {
    expect(picked(renderScreen(stateAfter([]), dealUi, texts))).toEqual([10])
  })

  it("marks no seat once the deal is finished", () => {
    expect(picked(renderScreen(stateAfter(dayActions), dealUi, texts))).toEqual([])
  })

  it("still marks the seats picked in the current stage", () => {
    expect(picked(renderScreen(stateAfter(dayActions), { ...dealUi, marks: [3] }, texts))).toEqual([3])
  })
})

describe("the night checks", () => {
  const nightTexts = new Proxy(texts.night, { get: (base, key) => (key === "check_who" ? "checks %{seat}" : base[key]) })
  const checkTexts = new Proxy(texts, { get: (base, name) => (name === "night" ? nightTexts : base[name]) })
  const night = [...dayActions, { type: "start_vote" }]

  it("names the don killed this night as the one who checks", () => {
    expect(renderScreen(stateAfter([...night, { type: "shoot", seats: [1] }]), emptyUi(), checkTexts)).toContain("checks 1")
  })

  it("names the sheriff killed this night as the one who checks", () => {
    const state = stateAfter([...night, { type: "shoot", seats: [2] }, { type: "don_check" }])

    expect(renderScreen(state, emptyUi(), checkTexts)).toContain("checks 2")
  })
})

describe("the review of a finished game", () => {
  const partway = [...dayActions, { type: "foul", seats: [5] }, { type: "nominate", seats: [6] }]
  const page = (ui = {}, texts_ = texts) => {
    document.body.innerHTML = renderScreen(stateAfter(partway), { ...emptyUi(), ...ui }, texts_, "", "rejected", { readOnly: true, review: true })
    return document.body
  }

  it("says the game is finished when the journal has no result", () => {
    expect([page().querySelector(".lp-eyebrow").textContent, page().querySelector(".lp-headline").textContent]).toEqual(["finish.eyebrow", "finish.done"])
  })

  it("sums up the journal in the work panel, not dimmed, in three columns", () => {
    expect([page().querySelector("#lp-work .lp-summary") !== null, page().querySelector(".lp-dim, .lp-main--read-only"), page().querySelectorAll(".lp-main > .lp-col").length])
      .toEqual([true, null, 3])
  })

  it("shows the roles and the secrets of the deal", () => {
    expect([page().querySelector('[data-seat="1"] [data-role="don"]') !== null, page().querySelector(".lp-log").textContent.includes("тайный план")]).toEqual([true, true])
  })

  it("shows the state of the send queue", () => {
    expect(page().querySelector(".lp-status--bad").textContent).toBe("connection.rejected")
  })

  it("filters the log by the chosen player, with nothing to delete", () => {
    expect([page({ filter: 6 }).querySelector(".lp-filter b").textContent, page({ filter: 6 }).querySelector("[data-delete]")]).toEqual(["6 И6", null])
  })
})

describe("renderScreen for a page that only shows", () => {
  const page = (readOnly) => {
    document.body.innerHTML = renderScreen(stateAfter(dayActions), emptyUi(), texts, "", "rejected", { readOnly })
    return document.body
  }

  it("leaves the work panel out, with its fields and key hints", () => {
    expect([page(true).querySelector("#lp-work"), page(true).querySelector(".lp-key")]).toEqual([null, null])
  })

  it("lays the seats and the journal out in two columns", () => {
    expect([...page(true).querySelectorAll(".lp-main--read-only > .lp-col")].map((column) => column.dataset.scroll)).toEqual(["seats", "log"])
  })

  it("dims the steps and the console", () => {
    expect([...page(true).querySelectorAll(".lp-dim")].map((node) => node.className)).toEqual(["lp-steps lp-dim", "lp-main lp-main--read-only lp-dim"])
  })

  it("offers to delete the unsent actions right after the status, only when told to", () => {
    document.body.innerHTML = renderScreen(stateAfter(dayActions), emptyUi(), texts, "", "rejected", { readOnly: true, silent: false, discardable: true })
    const offered = document.querySelector(".lp-status + button[type='button'][data-writer='ask_discard']").textContent

    expect([offered, page(true).querySelector(".lp-top").textContent]).toEqual(["writer.discard", "common.roles_hidden"])
  })

  it("does not show the state of a send queue that does not send", () => {
    expect(page(true).querySelector(".lp-status").textContent).toBe("")
  })

  it("keeps the journal", () => {
    expect(page(true).querySelector(".lp-log").children.length).toBeGreaterThan(0)
  })

  it("offers nothing to delete or cancel", () => {
    document.body.innerHTML = renderScreen(stateAfter([...dayActions, { type: "foul", seats: [5] }]), emptyUi(), texts, "", "saved", { readOnly: true })

    expect([document.querySelector("[data-delete], [data-cancel]"), document.querySelector('[data-seat="5"] .lp-dot--on').getAttributeNames()]).toEqual([null, ["class"]])
  })

  it("puts nothing between the panels, the seats and the records", () => {
    const panels = [".lp-main", '[data-scroll="seats"]', ".lp-log"].map((selector) => page(true).querySelector(selector))

    expect(panels.flatMap((panel) => [...panel.childNodes]).filter((node) => node.nodeType === Node.TEXT_NODE && node.textContent.trim())).toEqual([])
  })

  it("shows a saved connection and no hint unless told otherwise", () => {
    document.body.innerHTML = renderScreen(stateAfter(dayActions), emptyUi(), texts)

    expect([document.querySelector(".lp-status").textContent, document.querySelector(".lp-flash")]).toEqual(["connection.saved", null])
  })

  it("lets the writer delete a record and cancel a foul", () => {
    document.body.innerHTML = renderScreen(stateAfter([...dayActions, { type: "foul", seats: [5] }]), emptyUi(), texts)

    expect([document.querySelectorAll("[data-delete]").length > 0, document.querySelector(".lp-dot--on").dataset]).toMatchObject([true, { cancel: "cancel_foul", cancelSeat: "5" }])
  })

  it("keeps everything for the writer", () => {
    expect([page(false).querySelector("#lp-work") !== null, page(false).querySelector(".lp-dim"), page(false).querySelector(".lp-status").textContent])
      .toEqual([true, null, "connection.rejected"])
  })
})
