// A player's game at a glance, for the judge after the game: whom they nominated, voted for,
// suspected and called red, what they left in the will, and the same moves aimed at them, by day.
// Only data: the live protocol and the protocol form render it each in their own way.
import { ROUND_ENDS, roundAfter, rounds } from "live_protocol/game_sheet"
import { playerEvents } from "live_protocol/player_events"
import { readWill } from "live_protocol/will_parser"

// The order of the sections in a day. A claim has no target, so nobody receives one.
const MADE = ["nominate", "vote", "suspect", "red", "team", "check_request", "claim", "shown_check"]
const RECEIVED = ["nominate", "vote", "suspect", "red", "team", "check_request", "shown_check", "will"]
// On the zero circle the nominations and votes follow conventions, not the player's reading.
const NOT_ON_ZERO = ["nominate", "vote"]
const WILL_PARTS = ["sheriff", "wheel", "red", "black"]
const BLACK_ROLES = ["don", "mafia"]

// A seat with its real role, so a hit and a miss tell apart at a glance. An old text-only will may
// name a seat nobody sat at: it keeps the number, with no role.
const mark = (state, seat) => ({ seat, role: seat in state.players ? state.players[seat].role : null })
const marks = (state, seats) => seats.map((seat) => mark(state, seat))

const finishedEvent = (state) => state.log.findLast((event) => event.kind === "game_finished")

export function outcomeOf(state, seat) {
  const finished = finishedEvent(state)
  if (!finished) return null
  const { result } = finished.metadata
  if (result === "draw") return "draw"
  return (result === "mafia_victory") === BLACK_ROLES.includes(state.players[seat].role) ? "win" : "lose"
}

// Who is out of the game, how and when, in the order they left. A player brought back is not.
export function departures(state) {
  const gone = new Map()
  state.log.forEach((event) => {
    if (event.kind === "player_restored") event.target_seats.forEach((seat) => gone.delete(seat))
    if (event.kind !== "player_left") return
    const { reason, sanction = null } = event.metadata
    event.target_seats.forEach((seat) => {
      gone.set(seat, { ...mark(state, seat), name: state.players[seat].name, reason, sanction, phase: event.phase, day_number: event.day_number })
    })
  })
  return [...gone.values()]
}

// The kind of round each vote was cast in, by the same rule as the rounds of the sheet.
function roundTypes(state) {
  const types = new Map()
  let next = "main"
  state.log.forEach((event) => {
    if (event.kind === "vote") types.set(event, next)
    else if (ROUND_ENDS.includes(event.kind)) next = roundAfter(event)
  })
  return types
}

function madeItems(state, event, seat, types) {
  const seats = marks(state, event.target_seats)
  if (event.kind === "vote") return [{ seats, round: types.get(event), auto: event.metadata.auto.includes(seat) }]
  if (event.kind === "claim") return [{ seats, claim: event.metadata.role }]
  if (event.kind === "shown_check") return [{ seats, result: event.metadata.result }]
  return [{ seats }]
}

function receivedItems(state, event, seat, types) {
  if (event.kind === "vote") {
    const { voters } = event.metadata
    return voters.length ? [{ seats: marks(state, voters), round: types.get(event) }] : []
  }
  const by = [mark(state, event.actor_seat)]
  if (event.kind === "will") {
    const will = readWill(event)
    return WILL_PARTS.filter((part) => will[part].includes(seat)).map((part) => ({ seats: by, part }))
  }
  if (event.kind === "shown_check") return [{ seats: by, result: event.metadata.result }]
  return [{ seats: by }]
}

const sections = (order, entries) => order
  .map((kind) => ({ kind, items: entries.filter((entry) => entry.kind === kind).flatMap((entry) => entry.items) }))
  .filter((entry) => entry.items.length)

// The moves of one side, as { kind, items } per day; a day 0 nomination or vote is left out.
function onSide(events, order, items) {
  return events
    .filter((event) => order.includes(event.kind) && !(event.day_number === 0 && NOT_ON_ZERO.includes(event.kind)))
    .map((event) => ({ day: event.day_number, kind: event.kind, items: items(event) }))
}

function byDay(made, received) {
  const days = [...new Set([...made, ...received].map((entry) => entry.day))].sort((a, b) => a - b)
  return days.map((day) => ({
    day,
    made: sections(MADE, made.filter((entry) => entry.day === day)),
    received: sections(RECEIVED, received.filter((entry) => entry.day === day))
  }))
}

function willOf(state, event) {
  if (!event) return null
  const will = readWill(event)
  return { ...Object.fromEntries(WILL_PARTS.map((part) => [part, marks(state, will[part])])), plan: will.plan }
}

export function playerSummary(state, seat) {
  const player = state.players[seat]
  const types = roundTypes(state)
  const { actions, received } = playerEvents(state, seat)
  return {
    seat,
    name: player.name,
    role: player.role,
    outcome: outcomeOf(state, seat),
    left: departures(state).find((departure) => departure.seat === seat) ?? null,
    will: willOf(state, actions.findLast((event) => event.kind === "will")),
    days: byDay(
      onSide(actions, MADE, (event) => madeItems(state, event, seat, types)),
      onSide(received, RECEIVED, (event) => receivedItems(state, event, seat, types))
    )
  }
}

function roundOf(state, round) {
  return {
    round: round.type,
    votes: round.votes.map(({ candidates, voters }) => ({ seats: marks(state, candidates), voters: marks(state, voters) })),
    outcome: round.outcome,
    reason: round.reason
  }
}

// The game as a whole: the result, who left, and the nominations and votes of every day.
export function gameSummary(state) {
  const nominations = state.log.filter((event) => event.kind === "nominate")
  const voting = rounds(state)
  const days = [...new Set(nominations.map((event) => event.day_number))]
  return {
    result: finishedEvent(state)?.metadata.result ?? null,
    departures: departures(state),
    days: days.map((day) => ({
      day,
      nominations: nominations.filter((event) => event.day_number === day)
        .map((event) => ({ by: mark(state, event.actor_seat), seat: mark(state, event.target_seats[0]) })),
      rounds: voting.filter((round) => round.day === day).map((round) => roundOf(state, round))
    }))
  }
}
