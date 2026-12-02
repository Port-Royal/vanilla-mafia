// The rules of the game. An action of the judge becomes events, and the state is always the replay
// of the journal. No DOM and no network here, so the module runs in the browser and in tests alike.

// The version of these rules and of the events they write, the same number as
// GameProtocolEvent::RULES_VERSION. Bump both, and the conformance fixtures, on any change MafHost
// has to follow (see spec/fixtures/live_protocol/conformance/README.md).
export const RULES_VERSION = 2

const TABLE_SIZE = 10
const ROLE_SET = { don: 1, sheriff: 1, mafia: 2 }
const SPEECH_NOTES = { suspect: "suspect", red: "red", team: "team", check_request: "check_request" }
const CLAIM_ROLES = ["sheriff", "don"]
const SHOWN_RESULTS = ["red", "black", "sheriff", "not_sheriff"]
const SANCTION_LIMITS = { foul: 4, tech: 2 }
const SANCTION_COUNTERS = { foul: "fouls", tech: "tech" }
const FIRST_NIGHT_STEP = "night_shot"
const NIGHT_DONE = "night_done"
const DEAL_STAGES = ["deal", "roles"]
const BLACK_ROLES = ["don", "mafia"]
const MISS_KINDS = ["no_shot", "tactical"]
const RESULTS = ["peace_victory", "mafia_victory", "draw"]
const QUIET_NIGHTS_FOR_DRAW = 3
const FIRST_NIGHT = 1
const BEST_MOVE_SEATS = 3
const NO_POINTS_DEPARTURES = 2

const alive = (state, seat) => Boolean(state.players[seat]) && !state.players[seat].out
const tableSeat = (from, offset) => ((from + offset - 1) % TABLE_SIZE) + 1

function nextAlive(state, from) {
  for (let offset = 1; offset <= TABLE_SIZE; offset += 1) {
    const seat = tableSeat(from, offset)
    if (alive(state, seat)) return seat
  }
  return null
}

// The circle ends on reaching its first seat, whether or not that player is still in the game.
function nextInCircle(state, from) {
  for (let offset = 1; offset <= TABLE_SIZE; offset += 1) {
    const seat = tableSeat(from, offset)
    if (seat === state.firstSpeaker) return null
    if (alive(state, seat)) return seat
  }
  return null
}

const aliveSeats = (state) => Object.keys(state.players).map(Number).filter((seat) => alive(state, seat))
const newRound = (type, candidates) => ({ type, candidates, index: 0, votes: {} })

function moveSpeaker(state, seat) {
  state.speaker = seat
  if (seat === null) {
    state.stage = "vote"
    state.round = newRound("main", state.candidates)
  }
}

function toNight(state) {
  state.stage = FIRST_NIGHT_STEP
  state.round = null
  state.leaving = []
  state.nights += 1
  state.nightKilled = null
  state.missed = []
}

const inNight = (state) => state.stage.startsWith("night")
// The don and the sheriff make their checks if they were in the game when the night began, so the
// one killed by this night's shot still checks. A removal for a violation takes the check away.
export const nightPerformer = (state, role) => Object.keys(state.players).map(Number)
  .find((seat) => state.players[seat].role === role && (alive(state, seat) || seat === state.nightKilled))
const isBlack = (state, seat) => BLACK_ROLES.includes(state.players[seat].role)
const waitingShooters = (state) => aliveSeats(state).filter((seat) => isBlack(state, seat) && !state.missed.includes(seat))

// The step after this one. A step whose performer is gone is skipped, and a finished game ends the night.
function nightStepAfter(state, step) {
  if (state.pendingResult) return NIGHT_DONE
  if (step !== "night_don" && step !== "night_sheriff" && nightPerformer(state, "don")) return "night_don"
  if (step !== "night_sheriff" && nightPerformer(state, "sheriff")) return "night_sheriff"
  return NIGHT_DONE
}

function performerGone(state) {
  if (state.stage === "night_miss") return waitingShooters(state).length === 0
  if (state.stage === "night_don") return !nightPerformer(state, "don")
  return state.stage === "night_sheriff" && !nightPerformer(state, "sheriff")
}

function settleNight(state) {
  if (!inNight(state)) return
  if (state.pendingResult) state.stage = NIGHT_DONE
  else if (performerGone(state)) state.stage = nightStepAfter(state, state.stage)
}

function updatePendingResult(state) {
  const seats = aliveSeats(state)
  const blacks = seats.filter((seat) => isBlack(state, seat)).length
  const reds = seats.length - blacks
  if (blacks === 0) state.pendingResult = "peace_victory"
  else state.pendingResult = blacks >= reds ? "mafia_victory" : null
}

function updateDrawSuggestion(state) {
  const living = aliveSeats(state).length
  state.quietNights = living === state.aliveAtLastNight ? state.quietNights + 1 : 0
  state.aliveAtLastNight = living
  state.drawSuggested = state.quietNights >= QUIET_NIGHTS_FOR_DRAW
}

// The zero night is the deal and then the roles. Journals written before the deal came first hold
// the roles ahead of it, so the step still missing from the journal comes next, not a fixed one.
function closeZeroNightStep(state, other) {
  if (!state.log.some((event) => event.kind === other)) {
    state.stage = other
    return
  }
  state.firstSpeaker = nextAlive(state, 0)
  state.speaker = state.firstSpeaker
  state.stage = "speech"
}

function startSpeeches(state) {
  state.speaker = alive(state, state.firstSpeaker) ? state.firstSpeaker : nextAlive(state, state.firstSpeaker)
  state.stage = "speech"
}

// True when the votes still to come cannot catch the leader, so the outcome is already known.
export function voteDecided(round, seats) {
  const counts = Object.values(round.votes).map((voters) => voters.length).sort((a, b) => b - a)
  const voted = new Set(Object.values(round.votes).flat())
  const remaining = seats.filter((seat) => !voted.has(seat)).length
  const [leader = 0, second = 0] = counts
  return leader > second && leader > remaining
}

// Days only move forward, so a repeated removal lands on the vote already cancelled.
function applyRemoval(state, seat) {
  if (state.stage === "speech") {
    state.candidates = state.candidates.filter((candidate) => candidate !== seat)
    state.noVoteDay = state.day
  } else if (state.leavingAfter === "night" && ["best_move", "leaving"].includes(state.stage)) {
    state.noVoteDay = state.day
  } else if (state.stage !== "vote" || voteDecided(state.round, aliveSeats(state))) {
    state.noVoteDay = state.day + 1
  }
}

const APPLY = {
  deal(state, event) {
    state.deal = { mode: event.metadata.mode, shot: event.metadata.shot, sheriff: event.target_seats[0] ?? null, text: event.text }
    closeZeroNightStep(state, "roles")
  },
  roles(state, event) {
    Object.entries(event.metadata.roles).forEach(([seat, role]) => { state.players[seat].role = role })
    closeZeroNightStep(state, "deal")
  },
  speaker(state, event) {
    moveSpeaker(state, event.actor_seat)
  },
  nominate(state, event) {
    state.candidates.push(event.target_seats[0])
    state.nominatedBy[event.actor_seat] = event.target_seats[0]
  },
  nomination_cancelled(state, event) {
    const [seat] = event.target_seats
    state.candidates = state.candidates.filter((candidate) => candidate !== seat)
    Object.keys(state.nominatedBy).forEach((by) => {
      if (state.nominatedBy[by] === seat) delete state.nominatedBy[by]
    })
  },
  player_left(state, event) {
    event.target_seats.forEach((seat) => {
      if (state.day === 0 && !inNight(state)) state.zeroDepartures.push(seat)
      state.players[seat].out = true
      state.players[seat].outReason = event.metadata.reason
      state.players[seat].removedBy = event.metadata.sanction ?? null
      if (event.metadata.reason === "removed") applyRemoval(state, seat)
      if (state.speaker === seat) moveSpeaker(state, nextInCircle(state, seat))
      updatePendingResult(state)
      if (event.metadata.reason === "killed") {
        state.nightKilled = seat
        state.stage = nightStepAfter(state, "night_shot")
      } else {
        settleNight(state)
      }
    })
  },
  miss_shot(state, event) {
    state.missed.push(event.actor_seat)
    state.stage = "night_miss"
    settleNight(state)
  },
  don_check(state) {
    state.stage = nightStepAfter(state, "night_don")
  },
  sheriff_check(state) {
    state.stage = nightStepAfter(state, "night_sheriff")
  },
  night_closed(state) {
    state.day += 1
    state.firstSpeaker = nextAlive(state, state.firstSpeaker)
    state.candidates = []
    state.nominatedBy = {}
    updateDrawSuggestion(state)
    if (state.nightKilled) {
      state.leaving = [state.nightKilled]
      state.leavingAfter = "night"
      state.speaker = null
      state.stage = state.nights === FIRST_NIGHT ? "best_move" : "leaving"
    } else {
      state.leaving = []
      state.speaker = state.firstSpeaker
      state.stage = "speech"
    }
  },
  best_move(state) {
    state.stage = "leaving"
  },
  leaving_closed(state) {
    state.leaving.shift()
    if (state.leaving.length > 0 || state.pendingResult) return
    if (state.leavingAfter === "night") startSpeeches(state)
    else toNight(state)
  },
  game_finished(state) {
    state.stage = "finished"
  },
  vote(state, event) {
    const key = event.metadata.lift ? "lift" : event.target_seats[0]
    state.round.votes[key] = event.metadata.voters
    state.round.index += 1
  },
  round_closed(state, event) {
    const { outcome, leaders } = event.metadata
    if (outcome === "repeat" || outcome === "lift") {
      state.round = newRound(outcome, leaders)
    } else if (outcome === "leave") {
      state.leaving = leaders.filter((seat) => alive(state, seat))
      if (state.leaving.length > 0) {
        const [seat] = leaders
        const offered = state.day === 0 && leaders.length === 1 && !state.round.votes[seat].includes(seat)
        state.stage = offered ? "best_move" : "leaving"
        state.leavingAfter = "vote"
        state.round = null
      } else {
        toNight(state)
      }
    } else {
      toNight(state)
    }
  },
  vote_skipped: toNight,
  round_cancelled: toNight,
  foul(state, event) {
    state.players[event.target_seats[0]].fouls += 1
  },
  tech(state, event) {
    state.players[event.target_seats[0]].tech += 1
  },
  sanction_cancelled(state, event) {
    state.players[event.target_seats[0]][SANCTION_COUNTERS[event.metadata.sanction]] -= 1
  },
  player_restored(state, event) {
    event.target_seats.forEach((seat) => {
      Object.assign(state.players[seat], { out: false, outReason: null, removedBy: null })
      state.zeroDepartures = state.zeroDepartures.filter((departed) => departed !== seat)
      updatePendingResult(state)
    })
  }
}

function applyEvent(state, event) {
  if (Object.hasOwn(APPLY, event.kind)) APPLY[event.kind](state, event)
  state.log.push(event)
}

export function replay(players, events) {
  const state = {
    stage: "deal",
    day: 0,
    speaker: null,
    firstSpeaker: null,
    candidates: [],
    nominatedBy: {},
    round: null,
    leaving: [],
    noVoteDay: null,
    leavingAfter: null,
    nights: 0,
    nightKilled: null,
    missed: [],
    zeroDepartures: [],
    pendingResult: null,
    drawSuggested: false,
    quietNights: 0,
    aliveAtLastNight: players.length,
    deal: { mode: null, shot: null, sheriff: null, text: null },
    players: {},
    log: []
  }
  players.forEach(({ seat, name, role_code: role }) => {
    state.players[seat] = { name, role, fouls: 0, tech: 0, out: false, outReason: null, removedBy: null }
  })
  events.forEach((event) => applyEvent(state, event))
  return state
}

function phaseOf(state) {
  if (DEAL_STAGES.includes(state.stage)) return "deal"
  return inNight(state) ? "night" : "day"
}

const refuse = (error) => ({ events: [], error })

function write(state, kind, fields = {}) {
  return {
    events: [{
      kind,
      phase: phaseOf(state),
      day_number: state.day,
      actor_seat: fields.actor_seat ?? null,
      target_seats: fields.target_seats ?? [],
      text: fields.text ?? null,
      metadata: fields.metadata ?? {}
    }],
    error: null
  }
}

function completeFormRoles(state) {
  const roles = Object.values(state.players).map((player) => player.role)
  const counts = (code) => roles.filter((role) => role === code).length
  return Object.entries(ROLE_SET).every(([code, count]) => counts(code) === count) &&
    counts("peace") === roles.length - 4
}

function rolesFromSeats(state, seats) {
  if (new Set(seats).size !== 4 || !seats.every((seat) => state.players[seat])) return null
  // The judge sees them in the order they wake up on the zero night: the mafia, then the sheriff.
  const [don, mafia, otherMafia, sheriff] = seats
  const roles = {}
  Object.keys(state.players).forEach((seat) => { roles[seat] = "peace" })
  Object.assign(roles, { [don]: "don", [mafia]: "mafia", [otherMafia]: "mafia", [sheriff]: "sheriff" })
  return roles
}

function formRoles(state) {
  if (!completeFormRoles(state)) return null
  return Object.fromEntries(Object.entries(state.players).map(([seat, player]) => [seat, player.role]))
}

function oneSeat(action) {
  return action.seats?.length === 1 ? action.seats[0] : null
}

function nominate(state, action) {
  const seat = oneSeat(action)
  if (seat === null) return refuse("one_seat_required")
  if (!alive(state, seat)) return refuse("not_alive")
  if (state.candidates.includes(seat)) return refuse("already_candidate")
  if (Object.hasOwn(state.nominatedBy, state.speaker)) return refuse("already_nominated_today")
  return write(state, "nominate", { actor_seat: state.speaker, target_seats: [seat] })
}

function cancelNomination(state, action) {
  const seat = oneSeat(action)
  if (seat === null) return refuse("one_seat_required")
  if (!state.candidates.includes(seat)) return refuse("not_candidate")
  return write(state, "nomination_cancelled", { actor_seat: state.speaker, target_seats: [seat] })
}

// A move on a speech is the speaker's unless the judge names another player still at the table.
// The speech it was made on is stored with it either way.
function speechMove(state, action, kind, list) {
  const actor = action.actor ?? state.speaker
  if (!state.players[actor]) return refuse("seat_empty")
  if (!alive(state, actor)) return refuse("not_alive")
  const events = list.flatMap(({ target_seats, metadata }) =>
    write(state, kind, { actor_seat: actor, target_seats, metadata: { ...metadata, speech_seat: state.speaker } }).events)
  return { events, error: null }
}

function speechNote(state, action) {
  if (!action.seats?.length) return refuse("seats_required")
  const seats = [...new Set(action.seats)]
  if (!seats.every((seat) => state.players[seat])) return refuse("seat_empty")
  return speechMove(state, action, SPEECH_NOTES[action.type], [{ target_seats: seats }])
}

function claim(state, action) {
  if (!CLAIM_ROLES.includes(action.role)) return refuse("role_required")
  return speechMove(state, action, "claim", [{ metadata: { role: action.role } }])
}

function shownCheckRefusal(state, actor, checks) {
  const seats = checks.map(({ seat }) => seat)
  if (seats.length === 0) return "checks_required"
  if (!seats.every((seat) => state.players[seat])) return "seat_empty"
  if (seats.includes(actor)) return "own_check"
  if (new Set(seats).size < seats.length) return "check_twice"
  return checks.every(({ result }) => SHOWN_RESULTS.includes(result)) ? null : "result_required"
}

// The checks an opened player shows, one event per seat.
function shownCheck(state, action) {
  const checks = action.checks ?? []
  const refusal = shownCheckRefusal(state, action.actor ?? state.speaker, checks)
  if (refusal) return refuse(refusal)
  return speechMove(state, action, "shown_check", checks.map(({ seat, result }) => ({ target_seats: [seat], metadata: { result } })))
}

function setSpeaker(state, action) {
  const seat = oneSeat(action)
  if (seat === null) return refuse("one_seat_required")
  if (!alive(state, seat)) return refuse("not_alive")
  return write(state, "speaker", { actor_seat: seat })
}

const SPEECH_ACTIONS = {
  nominate,
  cancel_nomination: cancelNomination,
  set_speaker: setSpeaker,
  claim,
  shown_check: shownCheck,
  next_speaker: (state) => write(state, "speaker", { actor_seat: nextInCircle(state, state.speaker) }),
  start_vote: (state) => write(state, "speaker"),
  note(state, action) {
    if (!action.text?.trim()) return refuse("text_required")
    return write(state, "note", { actor_seat: state.speaker, text: action.text })
  }
}

function assignRoles(state, action) {
  if (state.stage !== "roles") return refuse("wrong_stage")
  const roles = action.seats ? rolesFromSeats(state, action.seats) : formRoles(state)
  if (!roles) return refuse("roles_incomplete")
  const previous = Object.fromEntries(Object.entries(state.players).map(([seat, player]) => [seat, player.role]))
  return write(state, "roles", { metadata: { roles, previous_roles: previous } })
}

function finishDeal(state, action) {
  if (state.stage !== "deal") return refuse("wrong_stage")
  const shot = action.shot ?? null
  const seats = action.seats ?? []
  if (seats.length > 1) return refuse("one_seat_required")
  if (![...seats, ...(shot === null ? [] : [shot])].every((seat) => state.players[seat])) return refuse("seat_empty")
  return write(state, "deal", { target_seats: seats, text: action.text, metadata: { mode: action.mode ?? null, shot } })
}

function sanctionSeat(state, action) {
  return action.seats?.length ? oneSeat(action) : state.speaker
}

function removePlayer(state, action) {
  const seat = sanctionSeat(state, action)
  if (seat === null) return refuse("one_seat_required")
  if (!alive(state, seat)) return refuse("not_alive")
  return write(state, "player_left", { target_seats: [seat], metadata: { reason: "removed" } })
}

function sanction(state, action) {
  const kind = action.type
  const seat = sanctionSeat(state, action)
  if (seat === null) return refuse("one_seat_required")
  if (!alive(state, seat)) return refuse("not_alive")

  const result = write(state, kind, { target_seats: [seat] })
  if (state.players[seat][SANCTION_COUNTERS[kind]] + 1 >= SANCTION_LIMITS[kind]) {
    result.events.push(...write(state, "player_left", { target_seats: [seat], metadata: { reason: "removed", sanction: kind } }).events)
  }
  return result
}

function cancelSanction(state, action) {
  const kind = action.type.replace("cancel_", "")
  const seat = sanctionSeat(state, action)
  if (seat === null) return refuse("one_seat_required")
  if (!state.players[seat]) return refuse("seat_empty")
  if (state.players[seat][SANCTION_COUNTERS[kind]] === 0) return refuse("no_sanction")

  const result = write(state, "sanction_cancelled", { target_seats: [seat], metadata: { sanction: kind } })
  if (state.players[seat].removedBy === kind) result.events.push(...write(state, "player_restored", { target_seats: [seat] }).events)
  return result
}

function liftRefusal(state, leaders) {
  const living = aliveSeats(state).length
  if (state.day === 0 && [5, 10].includes(leaders.length)) return "five_or_ten_zero"
  if (leaders.length === 3 && living === 9) return "three_of_nine"
  return leaders.length * 2 > living ? "over_half" : null
}

function tieOutcome(state, round, leaders) {
  if (round.type === "main" || leaders.length < round.candidates.length) return { outcome: "repeat", leaders }

  const reason = liftRefusal(state, leaders)
  return reason ? { outcome: "none", leaders, reason } : { outcome: "lift", leaders }
}

function roundOutcome(state) {
  const { round } = state
  if (round.type === "lift") {
    const majority = round.votes.lift.length * 2 > aliveSeats(state).length
    return { outcome: majority ? "leave" : "none", leaders: round.candidates }
  }

  const count = (seat) => (round.votes[seat] ?? []).length
  const top = Math.max(...round.candidates.map(count))
  const leaders = round.candidates.filter((seat) => count(seat) === top)
  return leaders.length === 1 ? { outcome: "leave", leaders } : tieOutcome(state, round, leaders)
}

function closingEvents(state) {
  const metadata = roundOutcome(state)
  const events = write(state, "round_closed", { target_seats: metadata.leaders, metadata }).events
  if (metadata.outcome !== "leave") return events

  const departing = metadata.leaders.filter((seat) => alive(state, seat))
  return events.concat(departing.flatMap((seat) => write(state, "player_left", { target_seats: [seat], metadata: { reason: "voted" } }).events))
}

// No candidate still at the table is left after the current one. A player who left can get no votes.
function lastCandidate(state) {
  const { round } = state
  return round.candidates.slice(round.index + 1).every((seat) => !alive(state, seat))
}

// Steps the judge has no say in: a candidate who left the table gets no votes, and the non-voters
// can only vote for the last candidate (4.4.9). Undo takes these back with the action that led here.
function autoVote(state) {
  if (state.stage !== "vote" || state.round.type === "lift") return []
  if (alive(state, state.round.candidates[state.round.index]) && !lastCandidate(state)) return []
  const { events } = voteFor(state, { seats: [] })
  return [...events, ...autoVote(simulate(state, events))]
}

function voteFor(state, action) {
  if (state.stage !== "vote") return refuse("wrong_stage")

  const { round } = state
  const marked = [...new Set(action.seats ?? [])]
  const voted = new Set(Object.values(round.votes).flat())
  if (!marked.every((seat) => alive(state, seat))) return refuse("not_alive")
  if (marked.some((seat) => voted.has(seat))) return refuse("already_voted")

  const lift = round.type === "lift"
  const candidate = round.candidates[round.index]
  if (!lift && !alive(state, candidate) && marked.length > 0) return refuse("not_alive")

  const last = lastCandidate(state)
  const auto = lift || !last || !alive(state, candidate) ? [] : aliveSeats(state).filter((seat) => !voted.has(seat) && !marked.includes(seat))
  const metadata = { voters: [...marked, ...auto], auto, ...(lift ? { lift } : {}) }
  const target_seats = lift ? round.candidates : [candidate]
  const { events } = write(state, "vote", { target_seats, metadata })

  const after = simulate(state, events)
  const everybodyVoted = aliveSeats(after).every((seat) => Object.values(after.round.votes).flat().includes(seat))
  if (lift || last || everybodyVoted) events.push(...closingEvents(after))
  return { events, error: null }
}

function shoot(state, action) {
  if (state.stage !== FIRST_NIGHT_STEP) return refuse("wrong_stage")
  const seat = oneSeat(action)
  if (seat === null) return refuse("one_seat_required")
  if (!alive(state, seat)) return refuse("not_alive")
  return {
    events: [
      ...write(state, "shot", { target_seats: [seat] }).events,
      ...write(state, "player_left", { target_seats: [seat], metadata: { reason: "killed" } }).events
    ],
    error: null
  }
}

function missShot(state, action) {
  if (state.stage !== FIRST_NIGHT_STEP && state.stage !== "night_miss") return refuse("wrong_stage")
  const miss = MISS_KINDS.includes(action.miss) ? action.miss : null
  const seat = oneSeat(action)
  if (miss === null && seat === null) return refuse("one_seat_required")
  if (miss === null && !alive(state, seat)) return refuse("not_alive")
  return write(state, "miss_shot", { actor_seat: waitingShooters(state)[0], target_seats: miss ? [] : [seat], metadata: { miss } })
}

function check(state, action, kind, step, role, resultOf) {
  if (state.stage !== step) return refuse("wrong_stage")
  const chosen = action.seats ?? []
  if (chosen.length > 1) return refuse("one_seat_required")
  // A player who left the table can still be checked; only an empty seat cannot.
  if (!chosen.every((seat) => state.players[seat])) return refuse("seat_empty")
  const result = chosen.length ? resultOf(chosen[0]) : null
  return write(state, kind, { actor_seat: nightPerformer(state, role), target_seats: chosen, metadata: { result } })
}

const donCheck = (state, action) => check(state, action, "don_check", "night_don", "don",
  (seat) => (state.players[seat].role === "sheriff" ? "sheriff" : "not_sheriff"))
const sheriffCheck = (state, action) => check(state, action, "sheriff_check", "night_sheriff", "sheriff",
  (seat) => (isBlack(state, seat) ? "black" : "red"))

// "Без баллов" (6.11.4) is only for the best move of the first-night victim; the day-0 best move
// (4.4.20) scores as usual whoever left in the zero circle.
export const bestMoveWithoutPoints = (state) =>
  state.leavingAfter === "night" && state.zeroDepartures.length >= NO_POINTS_DEPARTURES

// The best move is given only where the rules offer it, in its own stage before the leaving speech.
function bestMove(state, action) {
  if (state.stage !== "best_move") return refuse("wrong_stage")

  const [speaker] = state.leaving
  const chosen = action.seats ?? []
  const valid = new Set(chosen).size === BEST_MOVE_SEATS && chosen.length === BEST_MOVE_SEATS &&
    chosen.every((seat) => state.players[seat] && seat !== speaker)
  if (chosen.length > 0 && !valid) return refuse("three_seats_required")

  const metadata = bestMoveWithoutPoints(state) ? { no_points: true } : {}
  return write(state, "best_move", { actor_seat: speaker, target_seats: chosen, metadata })
}

// The will names a sheriff and a wheel (a seat each) and lists red and black seats, with an
// optional text. Every part is written, so readers need no defaults.
function willParts(action) {
  return {
    sheriff: action.sheriff ?? null,
    wheel: action.wheel ?? null,
    red: [...new Set(action.red ?? [])],
    black: [...new Set(action.black ?? [])]
  }
}

function willRefusal(state, parts, text) {
  const singles = [parts.sheriff, parts.wheel].filter((seat) => seat !== null)
  const named = [...singles, ...parts.red, ...parts.black]
  if (!text && named.length === 0) return "will_empty"
  if (!singles.every(Number.isInteger)) return "one_seat_required"
  if (!named.every((seat) => Number.isInteger(seat) && state.players[seat])) return "seat_empty"
  if (named.includes(state.leaving[0])) return "own_seat"
  return parts.red.some((seat) => parts.black.includes(seat)) ? "red_and_black" : null
}

function will(state, action) {
  if (state.stage !== "leaving" || state.leaving.length === 0) return refuse("wrong_stage")
  const metadata = willParts(action)
  const text = action.text?.trim() ? action.text : null
  const refusal = willRefusal(state, metadata, text)
  if (refusal) return refuse(refusal)
  return write(state, "will", { actor_seat: state.leaving[0], text, metadata })
}

function finishLeaving(state) {
  if (state.stage !== "leaving" || state.leaving.length === 0) return refuse("wrong_stage")
  return write(state, "leaving_closed", { actor_seat: state.leaving[0] })
}

function finishGame(state, action) {
  if (DEAL_STAGES.includes(state.stage) || state.stage === "finished") return refuse("wrong_stage")
  const result = action.result ?? state.pendingResult
  if (!RESULTS.includes(result)) return refuse("result_required")
  return write(state, "game_finished", { metadata: { result } })
}

function simulate(state, events) {
  const copy = structuredClone(state)
  events.forEach((event) => applyEvent(copy, event))
  return copy
}

function skipReason(state) {
  if (state.noVoteDay === state.day) return "cancelled"
  if (state.candidates.length === 0) return "no_candidates"
  return state.day === 0 && state.candidates.length === 1 ? "single_candidate_zero" : null
}

// What the rules make happen right after the judge's own action.
function consequences(before, after, events) {
  if (after.stage === NIGHT_DONE) return write(after, "night_closed").events
  if (before.stage === "speech" && after.stage === "vote") {
    const reason = skipReason(after)
    if (reason) return write(after, "vote_skipped", { metadata: { reason } }).events
  }
  const removed = events.some((event) => event.metadata.reason === "removed")
  if (removed && after.stage === "vote" && !voteDecided(after.round, aliveSeats(after))) {
    return write(after, "round_cancelled").events
  }
  return autoVote(after)
}

const SANCTION_ACTIONS = { remove_player: removePlayer, foul: sanction, tech: sanction, cancel_foul: cancelSanction, cancel_tech: cancelSanction }

// Each of these checks the stage itself.
const STAGE_ACTIONS = {
  assign_roles: assignRoles,
  finish_deal: finishDeal,
  vote_for: voteFor,
  shoot,
  miss_shot: missShot,
  don_check: donCheck,
  sheriff_check: sheriffCheck,
  best_move: bestMove,
  will,
  finish_leaving: finishLeaving,
  finish_game: finishGame
}

function route(state, action) {
  if (Object.hasOwn(STAGE_ACTIONS, action.type)) return STAGE_ACTIONS[action.type](state, action)
  if (Object.hasOwn(SANCTION_ACTIONS, action.type)) {
    if (DEAL_STAGES.includes(state.stage) || state.stage === "finished") return refuse("wrong_stage")
    return SANCTION_ACTIONS[action.type](state, action)
  }

  const speechAction = Object.hasOwn(SPEECH_NOTES, action.type) ? speechNote : SPEECH_ACTIONS[action.type]
  if (!speechAction) return refuse("unknown_action")
  if (state.stage !== "speech") return refuse("wrong_stage")
  return speechAction(state, action)
}

export function decide(state, action) {
  const result = route(state, action)
  if (result.error) return result

  const follow = consequences(state, simulate(state, result.events), result.events)
  return { events: [...result.events, ...follow], error: null }
}
