// Turns keys into actions for the machine. Keeps only what is being typed: anything that matters
// to the game goes through decide and into the journal. Keys are matched by event.code, so the
// keyboard layout makes no difference.

const SANCTIONS = { KeyF: "foul", KeyG: "tech", KeyX: "remove_player" }
const CANCELS = { KeyF: "cancel_foul", KeyG: "cancel_tech" }
const SPEECH_MULTI = { KeyS: "suspect", KeyR: "red", KeyT: "team", KeyC: "check_request" }
const NO_SANCTIONS = ["roles", "deal", "finished"]
const BEST_MOVE_SEATS = 3
// The parts of a will: a sheriff and a wheel take a seat each, the red and black take a list.
const WILL_PARTS = { KeyS: ["sheriff", "one"], KeyW: ["wheel", "one"], KeyR: ["red", "multi"], KeyM: ["black", "multi"] }
const OTHER_COLOR = { red: "black", black: "red" }
// A claim takes the role, a shown check the result for each seat.
const CLAIM_KEYS = { KeyS: "sheriff", KeyD: "don" }
const SHOWN_RESULT_KEYS = { KeyR: "red", KeyM: "black", KeyS: "sheriff", KeyN: "not_sheriff" }
// Moves another player can make on the speech. The rest stay the speaker's.
export const ACTOR_MOVES = [...Object.values(SPEECH_MULTI), "claim", "shown_check"]

const emptyWill = () => ({ text: "", sheriff: null, wheel: null, red: [], black: [] })

export function emptyUi() {
  return {
    pending: null,
    marks: [],
    deal: { mode: null, sheriff: null, text: "" },
    will: emptyWill(),
    miss: false,
    actor: null,
    reveal: false,
    tab: "log",
    filter: null
  }
}

export function digitOf(code) {
  const match = /^(?:Digit|Numpad)(\d)$/.exec(code)
  if (!match) return null
  return Number(match[1]) || 10
}

// The numpad has its own Enter, and a judge typing seats there confirms with it.
export function keyCode(code) {
  return code === "NumpadEnter" ? "Enter" : code
}

const toggle = (seats, seat) => (seats.includes(seat) ? seats.filter((other) => other !== seat) : [...seats, seat])
const open = (ui, type, mode, focus) => ({ ui: { ...ui, pending: { type, mode, seats: [] } }, ...(focus ? { focus } : {}) })
const fire = (ui, action) => ({
  ui: { ...ui, pending: null, marks: [], miss: false, actor: null },
  action: ui.actor && ACTOR_MOVES.includes(action.type) ? { ...action, actor: ui.actor } : action
})
// The player of a speech move belongs to that move: a move closed unsaved takes its player along,
// whether that player was named in the move or with A before it.
const close = (ui) => ({ ui: { ...ui, pending: null, ...(ACTOR_MOVES.includes(ui.pending.type) ? { actor: null } : {}) } })

function seatRefusal(state, seat) {
  const player = state.players[seat]
  if (!player) return "seat_empty"
  return player.out ? "not_alive" : null
}

// The player who makes the next move on the speech, when that is not the speaker.
function actorKey(ui, key, state) {
  const seat = digitOf(key.code)
  if (seat === null) return key.code === "Enter" ? close(ui) : { ui }
  const refusal = seatRefusal(state, seat)
  if (refusal) return { ui, hint: refusal }
  return { ui: { ...ui, pending: null, actor: ui.actor === seat ? null : seat } }
}

function roleKey(ui, key) {
  if (CLAIM_KEYS[key.code]) return fire(ui, { type: "claim", role: CLAIM_KEYS[key.code] })
  return key.code === "Enter" ? close(ui) : { ui }
}

// A seat, then its result; the same seat again changes the result. Enter saves them all. A seat the
// machine would refuse is refused as it is typed, so the list already typed is never lost.
function checksKey(ui, key, state) {
  const { pending } = ui
  const seat = digitOf(key.code)
  const shown = pending.checks.map((check) => check.seat)
  if (seat !== null) {
    if (!state.players[seat]) return { ui, hint: "seat_empty" }
    if (seat === (ui.actor ?? state.speaker)) return { ui, hint: "own_check" }
    return { ui: { ...ui, pending: { ...pending, seat, seats: [...shown.filter((other) => other !== seat), seat] } } }
  }
  const result = SHOWN_RESULT_KEYS[key.code]
  if (result) {
    if (pending.seat === null) return { ui, hint: "choose_seat" }
    const checks = [...pending.checks.filter((check) => check.seat !== pending.seat), { seat: pending.seat, result }]
    return { ui: { ...ui, pending: { ...pending, checks, seat: null, seats: checks.map((check) => check.seat) } } }
  }
  if (key.code !== "Enter") return { ui }
  if (pending.seat !== null) return { ui, hint: "result_required" }
  return pending.checks.length ? fire(ui, { type: "shown_check", checks: pending.checks }) : close(ui)
}

const PENDING_MODES = { actor: actorKey, role: roleKey, checks: checksKey }

// A seat named as the player of the move being typed. The speaker's seat, or the same seat again,
// gives the move back to the speaker. Whoever ends up with a shown check cannot be shown in it.
function pickActor(ui, seat, state) {
  const { actorPick: _waiting, ...pending } = ui.pending
  const refusal = seatRefusal(state, seat)
  if (refusal) return { ui, hint: refusal }
  const actor = seat === state.speaker || seat === ui.actor ? null : seat
  if (pending.mode === "checks" && pending.seats.includes(actor ?? state.speaker)) return { ui, hint: "own_check" }
  return { ui: { ...ui, pending, actor } }
}

// The move comes first and its player after: A waits for the player's seat. A claim has no seats of
// its own, so any number there names the player at once.
function actorMoveKey(ui, key, state) {
  const { pending } = ui
  if (key.code === "KeyA") {
    const { actorPick, ...rest } = pending
    return { ui: { ...ui, pending: actorPick ? rest : { ...rest, actorPick: true } } }
  }
  const seat = digitOf(key.code)
  if (seat !== null && (pending.actorPick || pending.mode === "role")) return pickActor(ui, seat, state)
  return null
}

// A seat is red or black, never both: listing it in one colour takes it out of the other.
function setWill(ui, part, value) {
  const will = { ...ui.will, [part]: value }
  const other = OTHER_COLOR[part]
  if (other) will[other] = ui.will[other].filter((seat) => !value.includes(seat))
  return { ui: { ...ui, pending: null, will } }
}

// The will is put together here and saved as one action. The leaving player cannot be named in it.
function willPartKey(ui, key, state) {
  const { pending } = ui
  const part = pending.will
  const seat = digitOf(key.code)
  if (seat !== null) {
    if (!state.players[seat]) return { ui, hint: "seat_empty" }
    if (seat === state.leaving[0]) return { ui, hint: "own_seat" }
    if (pending.mode === "one") return setWill(ui, part, ui.will[part] === seat ? null : seat)
    return { ui: { ...ui, pending: { ...pending, seats: toggle(pending.seats, seat) } } }
  }
  if (key.code !== "Enter") return { ui }
  return pending.mode === "multi" ? setWill(ui, part, pending.seats) : { ui: { ...ui, pending: null } }
}

function openWillPart(ui, [part, mode]) {
  return { ui: { ...ui, pending: { type: `will_${part}`, mode, seats: mode === "multi" ? [...ui.will[part]] : [], will: part } } }
}

const willWritten = (will) => Boolean(will.text.trim() || will.sheriff || will.wheel || will.red.length || will.black.length)

function pendingKey(ui, key, state) {
  const { pending } = ui
  if (pending.will) return willPartKey(ui, key, state)
  const actorMove = ACTOR_MOVES.includes(pending.type) && actorMoveKey(ui, key, state)
  if (actorMove) return actorMove
  if (PENDING_MODES[pending.mode]) return PENDING_MODES[pending.mode](ui, key, state)
  const seat = digitOf(key.code)
  if (seat !== null) {
    if (pending.mode === "one") return fire(ui, { type: pending.type, seats: [seat] })
    const seats = toggle(pending.seats, seat)
    return { ui: { ...ui, pending: { ...pending, seats } } }
  }
  if (key.code !== "Enter") return { ui }
  if (pending.applyToSpeaker) return fire(ui, { type: pending.type, seats: [] })
  if (pending.mode === "multi" && pending.seats.length) return fire(ui, { type: pending.type, seats: pending.seats })
  return close(ui)
}

function openSanction(ui, type) {
  const opened = open(ui, type, "one")
  opened.ui.pending.applyToSpeaker = true
  return opened
}

const STAGES = {
  roles(ui, key, seat) {
    if (seat !== null) return { ui: { ...ui, marks: toggle(ui.marks, seat) } }
    if (key.code !== "Enter") return { ui }
    return fire(ui, ui.marks.length ? { type: "assign_roles", seats: ui.marks } : { type: "assign_roles" })
  },
  deal(ui, key, seat) {
    if (seat !== null) return { ui: { ...ui, deal: { ...ui.deal, sheriff: ui.deal.sheriff === seat ? null : seat } } }
    const mode = { KeyS: "static", KeyD: "dynamic" }[key.code]
    if (mode) return { ui: { ...ui, deal: { ...ui.deal, mode: ui.deal.mode === mode ? null : mode } } }
    if (key.code === "KeyW") return { ui, focus: "deal_text" }
    if (key.code !== "Enter") return { ui }
    const { mode: chosen, sheriff, text } = ui.deal
    return fire(ui, { type: "finish_deal", mode: chosen, seats: sheriff ? [sheriff] : [], text: text || null })
  },
  speech(ui, key, seat) {
    if (seat !== null) return { ui, hint: "choose_action" }
    if (key.shift) return key.code === "KeyN" ? open(ui, "cancel_nomination", "one") : { ui }
    if (SPEECH_MULTI[key.code]) return open(ui, SPEECH_MULTI[key.code], "multi")
    if (key.code === "KeyN") return open(ui, "nominate", "one")
    if (key.code === "KeyA") return open(ui, "actor", "actor")
    if (key.code === "KeyO") return open(ui, "claim", "role")
    if (key.code === "KeyP") return { ui: { ...ui, pending: { type: "shown_check", mode: "checks", seats: [], checks: [], seat: null } } }
    if (key.code === "KeyM") return open(ui, "note", "text", "pending_text")
    if (key.code === "Space") return fire(ui, { type: "next_speaker" })
    if (key.code === "KeyV") return fire(ui, { type: "start_vote" })
    return { ui }
  },
  vote(ui, key, seat, state) {
    if (seat !== null) {
      const refusal = voterRefusal(state, seat)
      return refusal ? { ui, hint: refusal } : { ui: { ...ui, marks: toggle(ui.marks, seat) } }
    }
    return key.code === "Enter" ? fire(ui, { type: "vote_for", seats: ui.marks }) : { ui }
  },
  night_shot(ui, key, seat) {
    if (ui.miss) return STAGES.night_miss(ui, key, seat)
    if (seat !== null) return fire(ui, { type: "shoot", seats: [seat] })
    return key.code === "KeyM" ? { ui: { ...ui, miss: true } } : { ui }
  },
  night_miss(ui, key, seat) {
    if (seat !== null) return fire(ui, { type: "miss_shot", seats: [seat] })
    if (key.code === "Minus") return fire(ui, { type: "miss_shot", miss: "no_shot" })
    return key.code === "KeyT" ? fire(ui, { type: "miss_shot", miss: "tactical" }) : { ui }
  },
  night_don: (ui, key, seat) => nightCheck(ui, key, seat, "don_check"),
  night_sheriff: (ui, key, seat) => nightCheck(ui, key, seat, "sheriff_check"),
  best_move(ui, key, seat) {
    if (seat !== null) {
      const marks = toggle(ui.marks, seat)
      return marks.length === BEST_MOVE_SEATS ? fire(ui, { type: "best_move", seats: marks }) : { ui: { ...ui, marks } }
    }
    return key.code === "Enter" && ui.marks.length === 0 ? fire(ui, { type: "best_move", seats: [] }) : { ui }
  },
  finished(ui, key, seat) {
    return seat === null ? { ui } : { ui: { ...ui, filter: seat } }
  },
  leaving(ui, key, seat) {
    if (seat !== null) return { ui, hint: "choose_action" }
    if (key.code === "KeyT") return { ui, focus: "will_text" }
    if (WILL_PARTS[key.code]) return openWillPart(ui, WILL_PARTS[key.code])
    if (key.code === "Enter" && willWritten(ui.will)) return fire(ui, { type: "will", ...ui.will })
    return key.code === "Enter" || key.code === "Space" ? fire(ui, { type: "finish_leaving" }) : { ui }
  }
}

// A player who left the table cannot vote, and a player who voted for an earlier candidate cannot
// vote again, so neither number becomes a mark.
function voterRefusal(state, seat) {
  const player = state.players[seat]
  if (!player || player.out) return "not_alive"
  return Object.values(state.round.votes).flat().includes(seat) ? "already_voted" : null
}

function nightCheck(ui, key, seat, type) {
  if (seat !== null) return fire(ui, { type, seats: [seat] })
  return key.code === "Enter" ? fire(ui, { type, seats: [] }) : { ui }
}

function sanctionKey(ui, state, key) {
  if (NO_SANCTIONS.includes(state.stage)) return null
  if (key.shift && CANCELS[key.code]) return openSanction(ui, CANCELS[key.code])
  if (!key.shift && SANCTIONS[key.code]) return openSanction(ui, SANCTIONS[key.code])
  if (key.shift && key.code === "KeyD") return fire(ui, { type: "finish_game", result: "draw" })
  if (key.code === "KeyQ" && state.pendingResult) return fire(ui, { type: "finish_game" })
  return null
}

export function handleKey(ui, state, pressed) {
  if (pressed.repeat) return { ui }
  const key = { ...pressed, code: keyCode(pressed.code) }
  // An undo can change the speaker, so a move being typed would quietly change hands: it goes.
  if (key.ctrl) return key.code === "KeyZ" ? { ui: { ...ui, pending: null, actor: null }, undo: true } : { ui }
  if (key.code === "KeyH") return { ui: { ...ui, reveal: true } }
  if (key.code === "Escape") return { ui: { ...ui, pending: null, marks: [], miss: false, actor: null, filter: null } }
  if (ui.pending) return pendingKey(ui, key, state)

  const general = sanctionKey(ui, state, key)
  if (general) return general

  const stage = STAGES[state.stage]
  return stage ? stage(ui, key, digitOf(key.code), state) : { ui }
}

// The review of a finished game takes only the keys of the finished stage, wherever its journal stopped, and no undo.
export const reviewKey = (ui, key) => (key.ctrl ? { ui } : handleKey(ui, { stage: "finished" }, key))

export function rolesShown(state, ui) {
  if (ui.reveal || state.pendingResult || state.stage === "finished") return true
  return ["roles", "deal"].includes(state.stage) || state.stage.startsWith("night")
}

export function stamp(events, newId) {
  const actionId = newId()
  return events.map((event) => ({ ...event, client_id: newId(), action_id: actionId }))
}

export function undoGroup(events) {
  if (events.length === 0) return null
  const actionId = events.at(-1).action_id
  return {
    actionId,
    removed: events.filter((event) => event.action_id === actionId),
    kept: events.filter((event) => event.action_id !== actionId)
  }
}

const DELETABLE_FROM_MIDDLE = ["suspect", "red", "team", "check_request", "claim", "shown_check", "note", "will", "best_move"]

// Mirrors GameProtocolEvent.removable_group? so the judge hears the answer at once.
export function canDelete(events, actionId) {
  if (events.at(-1).action_id === actionId) return true
  return events.filter((event) => event.action_id === actionId).every(({ kind, day_number: day }) =>
    DELETABLE_FROM_MIDDLE.includes(kind) ||
    (kind === "nominate" && !events.some((event) => event.kind === "vote" && event.day_number === day)))
}

// The page's players already hold what a saved roles event wrote, so undoing it has to hand back
// what that event replaced, or the replay would keep showing the removed roles.
export function restorePlayers(players, removed) {
  const previous = Object.assign({}, ...removed.map((event) => event.metadata.previous_roles ?? {}))
  return players.map((player) => (Object.hasOwn(previous, player.seat) ? { ...player, role_code: previous[player.seat] } : player))
}
