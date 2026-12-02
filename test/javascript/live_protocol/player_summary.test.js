import { describe, expect, it } from "vitest"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"
import { departures, gameSummary, outcomeOf, playerSummary } from "../../../app/javascript/live_protocol/player_summary.js"

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))

// A will saved before its parts were stored is only text: { legacy: true } writes one like that.
function stateAfter(actions, table = players) {
  const events = []
  actions.forEach((action) => {
    const { events: produced, error } = decide(replay(table, events), action)
    expect(error).toBeNull()
    events.push(...produced.map((event) => (action.legacy ? { ...event, metadata: {} } : event)))
  })
  return replay(table, events)
}

// The don is 1, the mafia 3 and 4, the sheriff 2.
const start = [{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
// The zero circle: 1 suspects 4, calls 5 red and nominates 5, 2 nominates 6. 1, 2 and 3 vote
// for 5, the rest go to 6, who leaves with a will.
const zero = [
  { type: "suspect", seats: [4] }, { type: "red", seats: [5] }, { type: "nominate", seats: [5] }, { type: "next_speaker" },
  { type: "nominate", seats: [6] }, { type: "start_vote" }, { type: "vote_for", seats: [1, 2, 3] },
  { type: "will", sheriff: 2, red: [1], text: "план" }, { type: "finish_leaving" }
]
// 7 is shot and leaves a will written as text only.
const night = [
  { type: "shoot", seats: [7] }, { type: "don_check", seats: [2] }, { type: "sheriff_check", seats: [1] }, { type: "best_move" },
  { type: "will", text: "34ч 2ш", legacy: true }, { type: "finish_leaving" }
]
// Day 1: 2 opens as the sheriff and shows checks, 8 asks for a check on 2's speech. 2 nominates 3,
// 3 nominates 1; two ties go to a lift that takes 3 and 1 out. Then 9 takes a fourth foul.
const dayOne = [
  { type: "suspect", seats: [3] }, { type: "claim", role: "sheriff" },
  { type: "shown_check", checks: [{ seat: 1, result: "black" }, { seat: 5, result: "red" }] },
  { type: "check_request", actor: 8, seats: [4] }, { type: "team", seats: [3, 4] }, { type: "nominate", seats: [3] },
  { type: "next_speaker" }, { type: "nominate", seats: [1] }, { type: "next_speaker" }, { type: "start_vote" },
  { type: "vote_for", seats: [2, 5, 8, 9] }, { type: "vote_for", seats: [2, 5, 8, 9] }, { type: "vote_for", seats: [2, 5, 8, 9, 10] },
  { type: "foul", seats: [9] }, { type: "foul", seats: [9] }, { type: "foul", seats: [9] }, { type: "foul", seats: [9] }
]
const game = stateAfter([...start, ...zero, ...night, ...dayOne, { type: "finish_game", result: "draw" }])

const don = { seat: 1, role: "don" }
const sheriff = { seat: 2, role: "sheriff" }
const mafia = (seat) => ({ seat, role: "mafia" })
const peace = (seat) => ({ seat, role: "peace" })
const day = (summary, number) => summary.days.find((entry) => entry.day === number)
const section = (summary, number, side, kind) => day(summary, number)[side].find((entry) => entry.kind === kind)
const kinds = (summary, number, side) => day(summary, number)[side].map((entry) => entry.kind)

describe("playerSummary", () => {
  describe("the header", () => {
    it("names the player with the role and the outcome", () => {
      expect(playerSummary(game, 2)).toMatchObject({ seat: 2, name: "И2", role: "sheriff", outcome: "draw" })
    })

    it("has no departure for a player still at the table", () => {
      expect(playerSummary(game, 2).left).toBeNull()
    })

    it("tells how and when a player who left on day 1 left", () => {
      expect(playerSummary(game, 3).left).toEqual({ ...mafia(3), name: "И3", reason: "voted", sanction: null, phase: "day", day_number: 1 })
    })

    it("tells that a player was removed for fouls", () => {
      expect(playerSummary(game, 9).left).toMatchObject({ reason: "removed", sanction: "foul", day_number: 1 })
    })

    it("tells the night of a shot", () => {
      expect(playerSummary(game, 7).left).toMatchObject({ reason: "killed", phase: "night", day_number: 0 })
    })
  })

  describe("the player's own moves", () => {
    const summary = playerSummary(game, 2)

    it("lists the sections of the day in their order", () => {
      expect(kinds(summary, 1, "made")).toEqual(["nominate", "vote", "suspect", "team", "claim", "shown_check"])
    })

    it("lists the nomination with the real role of the target", () => {
      expect(section(summary, 1, "made", "nominate").items).toStrictEqual([{ seats: [mafia(3)] }])
    })

    it("lists a vote per round, the lift with all its candidates", () => {
      expect(section(summary, 1, "made", "vote").items).toStrictEqual([
        { seats: [mafia(3)], round: "main", auto: false },
        { seats: [mafia(3)], round: "repeat", auto: false },
        { seats: [mafia(3), don], round: "lift", auto: false }
      ])
    })

    it("marks a vote the player did not cast", () => {
      expect(section(playerSummary(game, 1), 1, "made", "vote").items.map((item) => item.auto)).toEqual([true, true])
    })

    it("lists suspects and teams", () => {
      expect([section(summary, 1, "made", "suspect").items, section(summary, 1, "made", "team").items])
        .toEqual([[{ seats: [mafia(3)] }], [{ seats: [mafia(3), mafia(4)] }]])
    })

    it("lists the red marks", () => {
      expect(section(playerSummary(game, 1), 0, "made", "red").items).toStrictEqual([{ seats: [peace(5)] }])
    })

    it("lists the role claim", () => {
      expect(section(summary, 1, "made", "claim").items).toStrictEqual([{ seats: [], claim: "sheriff" }])
    })

    it("lists each shown check with its result", () => {
      expect(section(summary, 1, "made", "shown_check").items).toStrictEqual([{ seats: [don], result: "black" }, { seats: [peace(5)], result: "red" }])
    })

    it("lists a check request made on another player's speech", () => {
      expect(section(playerSummary(game, 8), 1, "made", "check_request").items).toStrictEqual([{ seats: [mafia(4)] }])
    })
  })

  it("orders the days when the player's own moves start later", () => {
    expect(playerSummary(game, 4).days.map((entry) => entry.day)).toEqual([0, 1])
  })

  describe("the kind of round", () => {
    const toDayOne = [...start, { type: "start_vote" }, { type: "shoot", seats: [7] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }, { type: "finish_leaving" }]

    it("is the main vote for the first vote of the game", () => {
      const first = stateAfter([...toDayOne, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }, { type: "vote_for", seats: [2] }])

      expect(section(playerSummary(first, 2), 1, "made", "vote").items).toStrictEqual([{ seats: [peace(5)], round: "main", auto: false }])
    })

    it("stays a repeat over a foul between the rounds", () => {
      const fouled = stateAfter([
        ...start, ...zero, ...night, { type: "nominate", seats: [3] }, { type: "next_speaker" }, { type: "nominate", seats: [1] }, { type: "next_speaker" },
        { type: "start_vote" }, { type: "vote_for", seats: [2, 5, 8, 9] }, { type: "foul", seats: [10] }, { type: "vote_for", seats: [2, 5, 8, 9] }
      ])

      expect(section(playerSummary(fouled, 2), 1, "made", "vote").items.map((item) => item.round)).toEqual(["main", "repeat"])
    })

    it("is the main vote again after a repeat cut short by a removal", () => {
      const cut = stateAfter([
        ...start, ...zero, ...night, { type: "nominate", seats: [3] }, { type: "next_speaker" }, { type: "nominate", seats: [1] }, { type: "next_speaker" },
        { type: "start_vote" }, { type: "vote_for", seats: [2, 5, 8, 9] }, { type: "remove_player", seats: [10] },
        ...Array(3).fill({ type: "miss_shot", miss: "no_shot" }), { type: "don_check" }, { type: "sheriff_check" },
        { type: "nominate", seats: [8] }, { type: "start_vote" }
      ])

      expect(section(playerSummary(cut, 2), 2, "made", "vote").items).toStrictEqual([{ seats: [peace(8)], round: "main", auto: true }])
    })
  })

  describe("the zero circle", () => {
    it("leaves out the nominations and votes", () => {
      expect(kinds(playerSummary(game, 1), 0, "made")).toEqual(["suspect", "red"])
    })

    it("leaves out the nominations and votes aimed at the player", () => {
      expect(kinds(playerSummary(game, 5), 0, "received")).toEqual(["red"])
    })

    it("has no day for a player who was only nominated and voted on it", () => {
      expect(playerSummary(game, 6).days).toEqual([])
    })
  })

  describe("what was aimed at the player", () => {
    const summary = playerSummary(game, 1)

    it("lists the sections of the day in their order", () => {
      expect(kinds(summary, 1, "received")).toEqual(["nominate", "vote", "shown_check"])
    })

    it("names who nominated the player", () => {
      expect(section(summary, 1, "received", "nominate").items).toStrictEqual([{ seats: [mafia(3)] }])
    })

    it("names the voters of every round", () => {
      expect(section(summary, 1, "received", "vote").items).toStrictEqual([
        { seats: [don, mafia(3), mafia(4), peace(10)], round: "main" },
        { seats: [don, mafia(3), mafia(4), peace(10)], round: "repeat" },
        { seats: [sheriff, peace(5), peace(8), peace(9), peace(10)], round: "lift" }
      ])
    })

    it("leaves out a round in which nobody voted for the player", () => {
      const unvoted = stateAfter([...start, ...zero, ...night, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [8] }, { type: "start_vote" }, { type: "vote_for", seats: [] }])

      expect(kinds(playerSummary(unvoted, 5), 1, "received")).toEqual(["nominate"])
    })

    it("names who showed a check on the player", () => {
      expect(section(summary, 1, "received", "shown_check").items).toStrictEqual([{ seats: [sheriff], result: "black" }])
    })

    it("names who suspected the player and who asked to check them", () => {
      const fourth = playerSummary(game, 4)

      expect([section(fourth, 0, "received", "suspect").items, section(fourth, 1, "received", "check_request").items])
        .toEqual([[{ seats: [don] }], [{ seats: [peace(8)] }]])
    })

    it("names who put the player in a team", () => {
      expect(section(playerSummary(game, 3), 1, "received", "team").items).toStrictEqual([{ seats: [sheriff] }])
    })

    it("names each will that named the player and the part", () => {
      expect(section(summary, 0, "received", "will").items).toStrictEqual([{ seats: [peace(6)], part: "red" }])
    })

    it("reads the parts out of a will written as text", () => {
      expect([section(playerSummary(game, 2), 1, "received", "will").items, section(playerSummary(game, 3), 1, "received", "will").items])
        .toEqual([[{ seats: [peace(7)], part: "sheriff" }], [{ seats: [peace(7)], part: "black" }]])
    })
  })

  describe("the will", () => {
    it("is empty for a player who left none", () => {
      expect(playerSummary(game, 2).will).toBeNull()
    })

    it("names the seats of every part with their roles, and keeps the text", () => {
      expect(playerSummary(game, 6).will).toEqual({ sheriff: [sheriff], wheel: [], red: [don], black: [], plan: "план" })
    })

    it("reads a will written as text only", () => {
      expect(playerSummary(game, 7).will).toEqual({ sheriff: [sheriff], wheel: [], red: [], black: [mafia(3), mafia(4)], plan: "" })
    })

    // A text-only will was not checked against the table, so it may name a seat nobody sat at.
    it("names an empty seat in a text-only will without a role", () => {
      const nineSeated = stateAfter([...start, ...zero.slice(0, -2), { type: "will", text: "10к 2ш", legacy: true }], players.slice(0, 9))

      expect(playerSummary(nineSeated, 6).will).toEqual({ sheriff: [sheriff], wheel: [], red: [{ seat: 10, role: null }], black: [], plan: "" })
    })

    it("names the wheel", () => {
      const wheel = stateAfter([...start, ...zero.slice(0, -2), { type: "will", wheel: 3 }])

      expect(playerSummary(wheel, 6).will.wheel).toEqual([mafia(3)])
    })
  })
})

describe("outcomeOf", () => {
  const ended = (result) => stateAfter([...start, { type: "finish_game", result }])

  it("is empty while the game goes on", () => {
    expect(outcomeOf(stateAfter(start), 1)).toBeNull()
  })

  it.each([
    ["mafia_victory", 1, "win"], ["mafia_victory", 3, "win"], ["mafia_victory", 5, "lose"], ["mafia_victory", 2, "lose"],
    ["peace_victory", 1, "lose"], ["peace_victory", 5, "win"], ["draw", 5, "draw"], ["draw", 1, "draw"]
  ])("after %s gives seat %i a %s", (result, seat, outcome) => {
    expect(outcomeOf(ended(result), seat)).toBe(outcome)
  })
})

describe("departures", () => {
  it("lists who left, in order", () => {
    expect(departures(game).map(({ seat, reason }) => [seat, reason])).toEqual([[6, "voted"], [7, "killed"], [3, "voted"], [1, "voted"], [9, "removed"]])
  })

  it("keeps out a player named after leaving", () => {
    const named = stateAfter([...start, ...zero.slice(0, -2), { type: "finish_leaving" }, { type: "shoot", seats: [7] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }, { type: "finish_leaving" }, { type: "suspect", seats: [6] }])

    expect(departures(named).map(({ seat }) => seat)).toEqual([6, 7])
  })

  it("leaves out a player brought back", () => {
    const restored = stateAfter([...start, ...Array(4).fill({ type: "foul", seats: [9] }), { type: "cancel_foul", seats: [9] }])

    expect([departures(restored), playerSummary(restored, 9).left]).toEqual([[], null])
  })
})

describe("gameSummary", () => {
  const summary = gameSummary(game)

  it("gives the result", () => {
    expect(summary.result).toBe("draw")
  })

  it("has no result while the game goes on", () => {
    expect(gameSummary(stateAfter(start)).result).toBeNull()
  })

  it("lists who left", () => {
    expect(summary.departures).toEqual(departures(game))
  })

  it("groups the nominations by day, the zero circle included", () => {
    expect(summary.days.map((entry) => [entry.day, entry.nominations])).toEqual([
      [0, [{ by: don, seat: peace(5) }, { by: sheriff, seat: peace(6) }]],
      [1, [{ by: sheriff, seat: mafia(3) }, { by: mafia(3), seat: don }]]
    ])
  })

  it("lists the rounds of the day with their votes and outcome", () => {
    expect(summary.days[0].rounds).toEqual([{
      round: "main",
      votes: [{ seats: [peace(5)], voters: [don, sheriff, mafia(3)] }, { seats: [peace(6)], voters: [mafia(4), ...[5, 6, 7, 8, 9, 10].map(peace)] }],
      outcome: "leave",
      reason: null
    }])
  })

  it("names the kinds of the rounds after a tie", () => {
    expect(summary.days[1].rounds.map(({ round, outcome }) => [round, outcome])).toEqual([["main", "repeat"], ["repeat", "lift"], ["lift", "leave"]])
  })

  it("has no day when nobody was nominated", () => {
    const quiet = stateAfter([...start, { type: "start_vote" }])

    expect(gameSummary(quiet).days).toEqual([])
  })
})
