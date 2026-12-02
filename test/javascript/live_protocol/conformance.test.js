// @vitest-environment node
// Runs the shared conformance fixtures against machine.js. The format is described in
// spec/fixtures/live_protocol/conformance/README.md; MafHost runs the same files against its port.
import { readdirSync, readFileSync } from "node:fs"
import { describe, expect, it } from "vitest"
import { RULES_VERSION, decide, replay } from "../../../app/javascript/live_protocol/machine.js"

const SCHEMA_VERSION = 1
const DIR = new URL("../../../spec/fixtures/live_protocol/conformance/", import.meta.url)
const FIXTURE_KEYS = ["schema_version", "rules_version", "title", "rules", "players", "steps", "state"]
const STATE_KEYS = [
  "stage", "day", "speaker", "first_speaker", "candidates", "nominated_by", "round", "leaving", "no_vote_day",
  "alive", "out", "fouls", "tech", "roles", "zero_departures", "pending_result", "draw_suggested", "deal", "result"
]
// The judge's input of each action, as the README's action table lists it: a misspelt field would be ignored by
// machine.js and the fixture would pin the wrong expectation.
const SANCTION_FIELDS = ["seats"]
const ACTION_FIELDS = {
  finish_deal: ["mode", "shot", "seats", "text"],
  assign_roles: ["seats"],
  set_speaker: ["seats"],
  next_speaker: [],
  start_vote: [],
  nominate: ["seats"],
  cancel_nomination: ["seats"],
  suspect: ["seats", "actor"],
  red: ["seats", "actor"],
  team: ["seats", "actor"],
  check_request: ["seats", "actor"],
  claim: ["role", "actor"],
  shown_check: ["checks", "actor"],
  note: ["text"],
  vote_for: ["seats"],
  shoot: ["seats"],
  miss_shot: ["seats", "miss"],
  don_check: ["seats"],
  sheriff_check: ["seats"],
  best_move: ["seats"],
  will: ["sheriff", "wheel", "red", "black", "text"],
  finish_leaving: [],
  foul: SANCTION_FIELDS,
  tech: SANCTION_FIELDS,
  remove_player: SANCTION_FIELDS,
  cancel_foul: SANCTION_FIELDS,
  cancel_tech: SANCTION_FIELDS,
  finish_game: ["result"]
}

const files = readdirSync(DIR).filter((name) => name.endsWith(".json")).sort()
const load = (name) => JSON.parse(readFileSync(new URL(name, DIR), "utf8"))

const seatsOf = (state) => Object.keys(state.players).map(Number).sort((a, b) => a - b)
const bySeat = (state, value) => Object.fromEntries(seatsOf(state)
  .map((seat) => [String(seat), value(state.players[seat])])
  .filter(([, entry]) => entry !== null))
const counter = (count) => (count > 0 ? count : null)

// The part of the state both implementations must agree on, in the fixture's own names.
function summary(state) {
  const finished = state.log.find((event) => event.kind === "game_finished")
  return {
    stage: state.stage,
    day: state.day,
    speaker: state.speaker,
    first_speaker: state.firstSpeaker,
    candidates: state.candidates,
    nominated_by: Object.fromEntries(Object.entries(state.nominatedBy).map(([by, seat]) => [String(by), seat])),
    round: state.round && { type: state.round.type, candidates: state.round.candidates, votes: state.round.votes },
    leaving: state.leaving,
    no_vote_day: state.noVoteDay,
    alive: seatsOf(state).filter((seat) => !state.players[seat].out),
    out: bySeat(state, (player) => (player.out ? { reason: player.outReason, sanction: player.removedBy } : null)),
    fouls: bySeat(state, (player) => counter(player.fouls)),
    tech: bySeat(state, (player) => counter(player.tech)),
    roles: bySeat(state, (player) => player.role),
    zero_departures: state.zeroDepartures,
    pending_result: state.pendingResult,
    draw_suggested: state.drawSuggested,
    deal: state.deal,
    result: finished ? finished.metadata.result : null
  }
}

function checkState(state, expected, where) {
  const actual = summary(state)
  expect(Object.keys(expected).filter((key) => !STATE_KEYS.includes(key)), `${where}: unknown state fields`).toEqual([])
  Object.entries(expected).forEach(([key, value]) => expect(actual[key], `${where}: state.${key}`).toEqual(value))
}

function checkStep(step, where) {
  const keys = Object.keys(step)
  const shape = Object.hasOwn(step, "undo")
    ? step.undo === true && keys.every((key) => ["undo", "error", "state"].includes(key))
    : Object.hasOwn(step, "action") && Object.hasOwn(step, "events") !== Object.hasOwn(step, "error") &&
      keys.every((key) => ["action", "events", "error", "state"].includes(key))
  expect(shape, `${where}: a step is {action, events | error, state?} or {undo: true, error?, state?}`).toBe(true)
  if (step.action) checkAction(step.action, where)
}

function checkAction(action, where) {
  expect(Object.keys(ACTION_FIELDS), `${where}: action type`).toContain(action.type)
  const unknown = Object.keys(action).filter((key) => key !== "type" && !ACTION_FIELDS[action.type].includes(key))
  expect(unknown, `${where}: unknown fields of ${action.type}`).toEqual([])
  const checks = action.checks ?? []
  checks.forEach((check) => expect(Object.keys(check).sort(), `${where}: a check is {seat, result}`).toEqual(["result", "seat"]))
}

function checkPlayers(players) {
  players.forEach((player) => expect(Object.keys(player).sort(), "a player is {seat, role_code}").toEqual(["role_code", "seat"]))
}

// A finished game cannot be undone (API spec, "Finished game"): the undo is refused and the journal stays.
function undo(groups) {
  if (groups.at(-1).some((event) => event.kind === "game_finished")) return "game_finished"
  groups.pop()
  return null
}

// Each action's events form one group, the unit of undo: an undo drops the last group.
function run(fixture) {
  checkPlayers(fixture.players)
  const players = fixture.players.map(({ seat, role_code: role }) => ({ seat, name: null, role_code: role }))
  const groups = []
  const journal = () => replay(players, groups.flat())

  fixture.steps.forEach((step, index) => {
    const where = `step ${index + 1}`
    checkStep(step, where)
    if (step.undo) {
      expect(groups.length, `${where}: nothing to undo`).toBeGreaterThan(0)
      expect(undo(groups), `${where}: undo error`).toBe(step.error ?? null)
    } else {
      const { events, error } = decide(journal(), step.action)
      expect(error, `${where}: error`).toBe(step.error ?? null)
      expect(events, `${where}: events`).toEqual(step.events ?? [])
      if (events.length > 0) groups.push(events)
    }
    if (step.state) checkState(journal(), step.state, where)
  })

  expect(Object.keys(fixture.state).sort(), "final state lists every field").toEqual([...STATE_KEYS].sort())
  checkState(journal(), fixture.state, "final")
}

describe("live protocol conformance fixtures", () => {
  it("finds the fixtures", () => {
    expect(files.length).toBeGreaterThan(0)
  })

  describe.each(files)("%s", (name) => {
    const fixture = load(name)

    it("uses the supported schema and the current rules version", () => {
      expect(Object.keys(fixture).sort()).toEqual([...FIXTURE_KEYS].sort())
      expect([fixture.schema_version, fixture.rules_version]).toEqual([SCHEMA_VERSION, RULES_VERSION])
    })

    it("replays to the expected events and state", () => {
      run(fixture)
    })
  })
})
