// Builds the console's markup from the state. Secrets that must stay hidden are left out of the
// markup entirely rather than hidden with styles.
import { ACTOR_MOVES, rolesShown } from "live_protocol/console"
import { buildSheet } from "live_protocol/game_sheet"
import { byStage, coloredSeat, escapeHtml, fill } from "live_protocol/html"
import { bestMoveWithoutPoints, nightPerformer } from "live_protocol/machine"
import { playerEvents } from "live_protocol/player_events"
import { gameSummary, outcomeOf, playerSummary } from "live_protocol/player_summary"
import { renderGameSummary, renderPlayerSummary } from "live_protocol/summary_view"
import { readWill } from "live_protocol/will_parser"

const SECRET_KINDS = ["roles", "deal", "don_check", "sheriff_check", "miss_shot"]
const ROLE_LETTERS = { don: "don", sheriff: "sheriff", mafia: "mafia", peace: "peace" }
const SEATS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

const nameOf = (state, seat) => escapeHtml(state.players[seat]?.name)

function button(code, keyLabel, label, { shift = false, big = false, on = false, disabled = false } = {}) {
  const classes = ["lp-act", big ? "lp-act--big" : "", on ? "lp-act--on" : ""].filter(Boolean).join(" ")
  return `<button type="button" class="${classes}" data-code="${code}" data-shift="${shift}"${disabled ? " disabled" : ""}><span class="lp-key">${keyLabel}</span>${escapeHtml(label)}</button>`
}

function heading(eyebrow, title) {
  return `<div><div class="lp-eyebrow">${escapeHtml(eyebrow)}</div><p class="lp-headline">${title}</p></div>`
}

const prompt = (title, seats, hint, { by = "", after = "" } = {}) =>
  `<div class="lp-prompt"><b>${escapeHtml(title)}</b>${by}<div class="lp-picks">${seats.join(", ") || "…"}</div><small>${escapeHtml(hint)}</small>${after}</div>`

// A seat number for the side panel: on the colour of its role while the roles are shown, plain
// text otherwise, so the markup carries nothing about the roles by day.
const seatNumber = (state, shown, seat) => coloredSeat(seat, shown ? state.players[seat]?.role : null)

const seatsOf = (seat) => (seats) => seats.map(seat).join(", ")

const WILL_LISTS = ["red", "black", "sheriff", "wheel"]

// A will as read by readWill: its lists of seats and its plan.
function willParts(will, texts, seat, text) {
  const list = seatsOf(seat)
  const parts = WILL_LISTS.filter((name) => will[name].length).map((name) => `${text(texts.leaving[name])}: ${list(will[name])}`)
  if (will.plan) parts.push(`${text(texts.leaving.plan)}: ${text(will.plan)}`)
  return parts.join("; ")
}

// Plain text, for the preview of the will the judge is putting together.
export const willPreview = (draft, texts) => willParts(readWill({ text: draft.text, metadata: draft }), texts, String, String)
const willHtml = (will, texts, seat) => willParts(will, texts, seat, escapeHtml)

// Players at the table who have neither voted for an earlier candidate nor are marked now.
function notVotedHtml(state, ui, texts) {
  const voted = new Set([...Object.values(state.round.votes).flat(), ...ui.marks])
  const seats = SEATS.filter((seat) => state.players[seat] && !state.players[seat].out && !voted.has(seat))
  return seats.length ? `<div class="lp-not-voted">${fill(texts.vote.not_voted, { seats: seats.join(", ") })}</div>` : ""
}

// The deal sheriff stays in ui.deal so an undo back into the deal brings it back, but it is a
// pick only while the deal is open.
function seatMark(state, ui, seat) {
  return ui.marks.includes(seat) || ui.pending?.seats.includes(seat) || (state.stage === "deal" && ui.deal.sheriff === seat)
}

function seatHtml(state, ui, texts, seat, readOnly) {
  const player = state.players[seat]
  if (!player) return `<div class="lp-seat lp-seat--empty" data-seat="${seat}"><span class="lp-n">${seat}</span></div>`

  const classes = ["lp-seat"]
  if (state.speaker === seat || state.leaving[0] === seat) classes.push("lp-seat--speaking")
  if (seatMark(state, ui, seat)) classes.push("lp-seat--picked")
  if (player.out) classes.push("lp-seat--out")

  const role = rolesShown(state, ui) && ROLE_LETTERS[player.role]
    ? `<span class="lp-role lp-role--${player.role}" data-role="${player.role}">${escapeHtml(texts.roles[player.role])}</span>`
    : '<span class="lp-role"></span>'
  const cancel = (kind) => (readOnly ? "" : ` data-cancel="cancel_${kind}" data-cancel-seat="${seat}"`)
  const dots = (count, total, kind) => Array.from({ length: total }, (_unused, index) => (index < count
    ? `<span class="lp-dot lp-dot--${kind} lp-dot--on"${cancel(kind)}></span>`
    : `<span class="lp-dot lp-dot--${kind}"></span>`)).join("")
  const status = player.out ? texts.out[player.outReason] : ""

  return `<button type="button" class="${classes.join(" ")}" data-seat="${seat}">
    <span class="lp-n">${seat}</span>
    <span class="lp-name">${nameOf(state, seat)}<span class="lp-sub">${escapeHtml(status)}</span></span>
    ${role}<span class="lp-dots">${dots(player.fouls, 4, "foul")}</span><span class="lp-dots">${dots(player.tech, 2, "tech")}</span>
  </button>`
}

function stripHtml(state, texts) {
  const steps = [["deal", texts.strip.deal], ["zero", texts.strip.zero]]
  for (let number = 1; number <= Math.max(state.nights, state.day) + 1; number += 1) {
    steps.push([`night${number}`, fill(texts.strip.night, { number })], [`day${number}`, fill(texts.strip.day, { number })])
  }
  const current = currentStep(state)
  return steps.map(([id, label]) => `<span class="lp-step${id === current ? " lp-step--now" : ""}">${escapeHtml(label)}</span>`).join("")
}

function currentStep(state) {
  if (["roles", "deal"].includes(state.stage)) return "deal"
  if (state.stage.startsWith("night")) return `night${state.nights}`
  return state.day === 0 ? "zero" : `day${state.day}`
}

function sanctionsHtml(texts, disabled = false) {
  return `<div class="lp-group"><h3>${escapeHtml(texts.actions.sanctions)}</h3><div class="lp-actions">
    ${button("KeyF", "F", texts.actions.foul, { disabled })}${button("KeyG", "G", texts.actions.tech, { disabled })}${button("KeyX", "X", texts.actions.remove, { disabled })}
    ${button("KeyF", "⇧F", texts.actions.cancel_foul, { shift: true, disabled })}${button("KeyG", "⇧G", texts.actions.cancel_tech, { shift: true, disabled })}
  </div></div>`
}

// The checks shown so far with their results, and the seat still waiting for one.
function shownPicks(pending, texts) {
  const shown = pending.checks.map(({ seat, result }) => `${seat} ${escapeHtml(texts.sheet[`check_${result}`])}`)
  return pending.seat === null ? shown : [...shown, `${pending.seat} …`]
}

// The keys a move being typed waits for, as buttons too, so a tablet needs no keyboard.
const PENDING_KEYS = {
  role: (texts) => [["KeyS", "S", texts.sheet.sheriff], ["KeyD", "D", texts.sheet.don]],
  checks: (texts) => [
    ["KeyR", "R", texts.sheet.check_red], ["KeyM", "M", texts.sheet.check_black], ["KeyS", "S", texts.sheet.check_sheriff],
    ["KeyN", "N", texts.sheet.check_not_sheriff], ["Enter", "Enter", texts.pending.save]
  ],
  multi: (texts) => [["Enter", "Enter", texts.pending.save]]
}

// Esc as a button too: a tablet has no other way out of a move tapped by mistake.
function pendingKeysHtml(pending, texts) {
  const keys = [...(PENDING_KEYS[pending.mode]?.(texts) ?? []), ["Escape", "Esc", texts.pending.cancel]]
  return `<div class="lp-actions">${keys.map(([code, label, text]) => button(code, label, text)).join("")}</div>`
}

const isActorMove = (pending) => Boolean(pending) && ACTOR_MOVES.includes(pending.type)

// Whose move is being typed: the speaker's unless another player was named, or the question after A.
function moveByHtml(state, ui, texts) {
  if (ui.pending.actorPick) return `<span class="lp-by lp-by--pick">${escapeHtml(texts.pending.by_pick)}</span>`
  const seat = ui.actor ?? state.speaker
  return `<span class="lp-by">${escapeHtml(texts.pending.by)} <span class="lp-num">${seat}</span> ${nameOf(state, seat)}</span>`
}

function pendingHtml(state, ui, texts) {
  const { pending } = ui
  if (!pending) return ""
  const title = texts.pending[pending.type]
  if (pending.mode === "text") {
    return `<div class="lp-prompt"><b>${escapeHtml(title)}</b><input id="lp-pending-text" class="lp-input" autocomplete="off"><small>${escapeHtml(texts.pending.text_hint)}</small>${pendingKeysHtml(pending, texts)}</div>`
  }
  const picks = pending.mode === "checks" ? shownPicks(pending, texts) : pending.seats
  const hint = texts.pending[`${pending.mode}_hint`]
  const keys = pendingKeysHtml(pending, texts)
  if (!isActorMove(pending)) return prompt(title, picks, hint, { after: keys })
  return prompt(title, picks, hint, { by: moveByHtml(state, ui, texts), after: `<small>${escapeHtml(texts.pending.by_hint)}</small>${keys}` })
}

// The player named with A before the move: once the move is typed its prompt names them instead.
function actorHtml(state, ui, texts) {
  if (!ui.actor || isActorMove(ui.pending)) return ""
  return `<div class="lp-prompt"><b>${escapeHtml(texts.speech.actor)}</b> <span class="lp-num">${ui.actor}</span> ${nameOf(state, ui.actor)}<small>${escapeHtml(texts.speech.actor_hint)}</small></div>`
}

const finishHtml = (state, texts, disabled = false) => {
  const result = state.pendingResult
    ? `<div class="lp-good">${escapeHtml(texts.results[state.pendingResult])}</div>${button("KeyQ", "Q", texts.actions.finish, { big: true, disabled })}`
    : ""
  const draw = state.drawSuggested ? `<div class="lp-warn">${escapeHtml(texts.finish.draw_suggested)}</div>` : ""
  return `${result}${draw}${button("KeyD", "⇧D", texts.actions.draw, { shift: true, disabled })}`
}

const STAGE_VIEWS = {
  roles(state, ui, texts) {
    return `${heading(texts.roles.eyebrow, escapeHtml(texts.roles.title))}
      ${prompt(texts.roles.prompt, ui.marks, texts.roles.hint)}
      <div class="lp-bar">${button("Enter", "Enter", texts.roles.go, { big: true })}</div>`
  },
  deal(state, ui, texts) {
    return `${heading(texts.deal.eyebrow, escapeHtml(texts.deal.title))}
      <div class="lp-actions">${button("KeyS", "S", texts.deal.static, { on: ui.deal.mode === "static" })}${button("KeyD", "D", texts.deal.dynamic, { on: ui.deal.mode === "dynamic" })}</div>
      <div class="lp-group"><h3>${escapeHtml(texts.deal.sheriff)}</h3><div>${ui.deal.sheriff ? `${ui.deal.sheriff} ${nameOf(state, ui.deal.sheriff)}` : escapeHtml(texts.deal.sheriff_hint)}</div></div>
      <div class="lp-prompt"><label for="lp-deal-text"><b>${escapeHtml(texts.deal.text)}</b></label><input id="lp-deal-text" class="lp-input" value="${escapeHtml(ui.deal.text)}" autocomplete="off"><small>${escapeHtml(texts.deal.text_hint)}</small></div>
      <div class="lp-bar">${button("Enter", "Enter", texts.deal.go, { big: true })}</div>`
  },
  // While a move is typed its keys mean something else (S is the sheriff of a claim, R a red check),
  // so the speech's own buttons are locked: a mis-tap cannot save a move. A stays open to name the player.
  speech(state, ui, texts) {
    const candidates = state.candidates.map((seat) => `<button type="button" class="lp-chip" data-cancel="cancel_nomination" data-cancel-seat="${seat}">${seat} ×</button>`).join("")
    const disabled = Boolean(ui.pending)
    const act = (code, key, label) => button(code, key, label, { disabled })
    return `${heading(texts.speech.eyebrow, `<span class="lp-num">${state.speaker}</span> ${nameOf(state, state.speaker)}`)}
      ${state.noVoteDay === state.day ? `<div class="lp-warn">${escapeHtml(texts.speech.no_vote)}</div>` : ""}
      ${actorHtml(state, ui, texts)}${pendingHtml(state, ui, texts)}
      <div class="lp-actions">
        ${act("KeyS", "S", texts.actions.suspect)}${act("KeyR", "R", texts.actions.red)}${act("KeyT", "T", texts.actions.team)}
        ${act("KeyC", "C", texts.actions.check_request)}${act("KeyN", "N", texts.actions.nominate)}${act("KeyM", "M", texts.actions.note)}
      </div>
      <div class="lp-actions">
        ${button("KeyA", "A", texts.actions.actor, { on: Boolean(ui.actor || ui.pending?.actorPick) })}${act("KeyO", "O", texts.actions.claim)}${act("KeyP", "P", texts.actions.shown_check)}
      </div>
      <div class="lp-group"><h3>${escapeHtml(texts.speech.candidates)}</h3><div class="lp-chips">${candidates || escapeHtml(texts.speech.no_candidates)}</div></div>
      ${sanctionsHtml(texts, disabled)}
      <div class="lp-bar">${button("Space", "Space", texts.speech.next, { big: true, disabled })}${act("KeyV", "V", texts.speech.to_vote)}${finishHtml(state, texts, disabled)}</div>`
  },
  vote(state, ui, texts) {
    const { round } = state
    const lift = round.type === "lift"
    const title = lift ? fill(texts.vote.lift, { seats: round.candidates.join(", ") }) : `<span class="lp-num">${round.candidates[round.index]}</span> ${nameOf(state, round.candidates[round.index])}`
    const rows = round.candidates.map((seat, index) => {
      const voters = round.votes[seat] ?? []
      return `<div class="lp-vote${!lift && index === round.index ? " lp-vote--now" : ""}"><span>${seat} ${nameOf(state, seat)}</span><span class="lp-cnt">${voters.length}</span><span>${voters.join(", ")}</span></div>`
    }).join("")
    return `${heading(texts.vote[round.type], title)}
      ${pendingHtml(state, ui, texts)}
      <div class="lp-group">${rows}</div>
      ${prompt(texts.vote.marks, ui.marks, texts.vote.hint)}
      ${notVotedHtml(state, ui, texts)}
      ${sanctionsHtml(texts)}
      <div class="lp-bar">${button("Enter", "Enter", texts.vote.go, { big: true })}${finishHtml(state, texts)}</div>`
  },
  night_shot(state, ui, texts) {
    if (ui.miss) return STAGE_VIEWS.night_miss(state, ui, texts)
    return `${heading(texts.night.shot_eyebrow, escapeHtml(texts.night.shot))}
      ${pendingHtml(state, ui, texts)}
      <div class="lp-bar">${button("KeyM", "M", texts.night.miss, { big: true })}</div>${sanctionsHtml(texts)}${finishHtml(state, texts)}`
  },
  night_miss(state, ui, texts) {
    const shooter = Object.keys(state.players).map(Number).find((seat) => !state.players[seat].out && ["don", "mafia"].includes(state.players[seat].role) && !state.missed.includes(seat))
    return `${heading(texts.night.miss_eyebrow, fill(texts.night.miss_who, { seat: shooter }))}
      ${pendingHtml(state, ui, texts)}
      <div class="lp-actions">${button("Minus", "−", texts.night.no_shot)}${button("KeyT", "T", texts.night.tactical)}</div>${sanctionsHtml(texts)}`
  },
  night_don: (state, ui, texts) => checkView(state, ui, texts, "don"),
  night_sheriff: (state, ui, texts) => checkView(state, ui, texts, "sheriff"),
  best_move(state, ui, texts) {
    return `${heading(texts.best.eyebrow, `<span class="lp-num">${state.leaving[0]}</span> ${nameOf(state, state.leaving[0])}`)}
      ${bestMoveWithoutPoints(state) ? `<div class="lp-warn">${escapeHtml(texts.best.no_points)}</div>` : ""}
      ${pendingHtml(state, ui, texts)}
      ${prompt(texts.best.prompt, ui.marks, texts.best.hint)}
      <div class="lp-bar">${button("Enter", "Enter", texts.best.skip)}</div>${sanctionsHtml(texts)}`
  },
  leaving(state, ui, texts) {
    if (state.leaving.length === 0) return `${heading(texts.finish.eyebrow, escapeHtml(texts.results[state.pendingResult]))}<div class="lp-bar">${finishHtml(state, texts)}</div>`
    return `${heading(texts.leaving.eyebrow, `<span class="lp-num">${state.leaving[0]}</span> ${nameOf(state, state.leaving[0])}`)}
      ${pendingHtml(state, ui, texts)}
      <div class="lp-prompt"><label for="lp-will"><b>${escapeHtml(texts.leaving.will)}</b></label><input id="lp-will" class="lp-input" value="${escapeHtml(ui.will.text)}" autocomplete="off">
        <div id="lp-will-preview" class="lp-preview">${escapeHtml(willPreview(ui.will, texts))}</div><small>${escapeHtml(texts.leaving.hint)}</small></div>
      <div class="lp-actions">
        ${button("KeyS", "S", texts.leaving.sheriff_key)}${button("KeyW", "W", texts.leaving.wheel_key)}${button("KeyR", "R", texts.leaving.red_key)}
        ${button("KeyM", "M", texts.leaving.black_key)}${button("KeyT", "T", texts.leaving.text_key)}
      </div>
      ${sanctionsHtml(texts)}
      <div class="lp-bar">${button("Enter", "Enter", texts.leaving.next, { big: true })}${finishHtml(state, texts)}</div>`
  },
  finished(state, ui, texts) {
    if (!texts.summary) return `${heading(texts.finish.eyebrow, escapeHtml(texts.finish.done))}<div class="lp-group">${escapeHtml(texts.filter.hint)}</div>`
    const summary = gameSummary(state)
    // A game finished on the protocol form has no result in its journal.
    const title = summary.result ? heading(texts.finish.done, escapeHtml(texts.results[summary.result])) : heading(texts.finish.eyebrow, escapeHtml(texts.finish.done))
    return `${title}${pickerHtml(state, ui, texts)}${chosenSummary(state, ui, texts, summary)}`
  }
}

// Every player of the finished game, picked by the key of the seat like on the keyboard.
function pickerHtml(state, ui, texts) {
  const picks = SEATS.filter((seat) => state.players[seat]).map((seat) => {
    const classes = ui.filter === seat ? "lp-pick lp-pick--on" : "lp-pick"
    return `<button type="button" class="${classes}" data-code="Digit${seat % 10}" data-shift="false">${coloredSeat(seat, state.players[seat].role)} <span class="lp-name">${nameOf(state, seat)}</span></button>`
  })
  return `<div class="lp-group"><h3>${escapeHtml(texts.summary.pick)}</h3><div class="lp-picker">${picks.join("")}</div></div>`
}

function chosenSummary(state, ui, texts, summary) {
  if (ui.filter === null) return renderGameSummary(summary, texts)
  if (!state.players[ui.filter]) return `<div class="lp-group">${escapeHtml(texts.filter.empty_seat)}</div>`
  return renderPlayerSummary(playerSummary(state, ui.filter), texts)
}

function checkView(state, ui, texts, role) {
  const seat = nightPerformer(state, role)
  return `${heading(texts.night[`${role}_eyebrow`], fill(texts.night.check_who, { seat }))}
    ${pendingHtml(state, ui, texts)}
    <div class="lp-bar">${button("Enter", "Enter", texts.night.skip)}</div>${sanctionsHtml(texts)}`
}

function entryDetail(event, texts, seat) {
  if (event.kind === "will") return willHtml(readWill(event), texts, seat)
  if (event.kind === "claim") return escapeHtml(texts.log[`claim_${event.metadata.role}`])
  if (event.kind === "shown_check") return escapeHtml(texts.sheet[`check_${event.metadata.result}`])
  return escapeHtml(event.text)
}

// A move another player made on someone's speech names that speech.
function onSpeech(event, texts, seat) {
  const speech = event.metadata.speech_seat
  if (!speech || speech === event.actor_seat) return ""
  return escapeHtml(texts.log.on_speech).replaceAll("%{seat}", seat(speech))
}

// A record of the log. The protocol form shows the log of a finished game read-only, with the
// records of one player highlighted.
export function logEntry(state, ui, texts, event, { readOnly = false, hit = false } = {}) {
  const roles = rolesShown(state, ui)
  const shown = roles || !SECRET_KINDS.includes(event.kind)
  const seat = (number) => seatNumber(state, roles, number)
  const body = shown
    ? [escapeHtml(texts.log[`kind_${event.kind}`]), seatsOf(seat)(event.target_seats), entryDetail(event, texts, seat), onSpeech(event, texts, seat)].filter(Boolean).join(" ")
    : escapeHtml(texts.log.hidden)
  const actor = shown && event.actor_seat ? seat(event.actor_seat) : ""
  const remove = readOnly ? "" : `<button type="button" class="lp-x" data-delete="${escapeHtml(event.action_id)}" aria-label="${escapeHtml(texts.log.delete)}">×</button>`
  return `<div class="lp-entry${hit ? " lp-entry--hit" : ""}"><span class="lp-a">${actor}</span><span>${body}</span>${remove}</div>`
}

// Cells are markup: the callers escape the text and colour the seats.
function table(rows) {
  return `<table>${rows.map((cells) => `<tr>${cells.map((cell) => `<td>${cell}</td>`).join("")}</tr>`).join("")}</table>`
}

const headerRow = (labels) => labels.map(escapeHtml)

function section(title, body) {
  return `<div><h4>${escapeHtml(title)}</h4>${body}</div>`
}

function dealSection(deal, texts, seat) {
  if (!deal) return section(texts.sheet.deal, escapeHtml(texts.log.hidden))
  const parts = [
    deal.mode ? escapeHtml(texts.deal[deal.mode]) : "",
    deal.sheriff ? escapeHtml(texts.sheet.claimed_sheriff).replaceAll("%{seat}", seat(deal.sheriff)) : "",
    escapeHtml(deal.text)
  ].filter(Boolean)
  return section(texts.sheet.deal, parts.join("; ") || escapeHtml(texts.sheet.nothing))
}

function missesHtml(misses, texts, seat) {
  if (!misses) return ""
  return misses.map(({ night, shooter, target, miss }) => `<div>${escapeHtml(fill(texts.strip.night, { number: night }))}: ${seat(shooter)} → ${miss ? escapeHtml(texts.night[miss]) : seat(target)}</div>`).join("")
}

function checksSection(checks, texts, seat) {
  if (!checks) return section(texts.sheet.checks, escapeHtml(texts.log.hidden))
  const cell = (check) => (check ? `${seat(check.seat)} ${escapeHtml(texts.sheet[`check_${check.result}`])}` : "—")
  const rows = checks.map(({ night, don, sheriff }) => [night, cell(don), cell(sheriff)])
  return section(texts.sheet.checks, rows.length ? table([headerRow([texts.sheet.night, texts.sheet.don, texts.sheet.sheriff]), ...rows]) : escapeHtml(texts.sheet.nothing))
}

function roundHtml(round, texts, seat) {
  const list = seatsOf(seat)
  const rows = round.votes.map(({ candidates, voters }) => [list(candidates), voters.length, list(voters)])
  const title = `${round.day === 0 ? texts.strip.zero : fill(texts.strip.day, { number: round.day })}, ${texts.sheet[`round_${round.type}`]}`
  const outcome = round.outcome ? `<div>${escapeHtml(texts.sheet[`outcome_${round.outcome}`])}${round.reason ? `: ${escapeHtml(texts.sheet[`reason_${round.reason}`])}` : ""}</div>` : ""
  return section(title, table([headerRow([texts.sheet.candidate, texts.sheet.count, texts.sheet.voters]), ...rows]) + outcome)
}

function renderSheet(state, ui, texts) {
  const roles = rolesShown(state, ui)
  const sheet = buildSheet(state, { rolesShown: roles })
  const seat = (number) => seatNumber(state, roles, number)
  const shots = sheet.shots.length ? table([sheet.shots.map(({ target }) => seat(target))]) : escapeHtml(texts.sheet.nothing)
  const hint = sheet.sheriffBonusHint ? `<div class="lp-good">${escapeHtml(texts.sheet.sheriff_bonus)}</div>` : ""
  const wills = sheet.wills.map((will) => `<div><b>${seat(will.seat)}</b> ${willHtml(will, texts, seat)}</div>`).join("")
  const moves = sheet.bestMoves.map(({ seat: author, seats, noPoints }) => `<div><b>${seat(author)}</b> ${seatsOf(seat)(seats)}${noPoints ? ` (${escapeHtml(texts.sheet.no_points)})` : ""}</div>`).join("")
  return `<div class="lp-sheet">
    ${dealSection(sheet.deal, texts, seat)}${hint}
    ${section(texts.sheet.shots, shots + missesHtml(sheet.misses, texts, seat))}
    ${checksSection(sheet.checks, texts, seat)}
    ${sheet.rounds.map((round) => roundHtml(round, texts, seat)).join("")}
    ${section(texts.sheet.wills, wills + moves || escapeHtml(texts.sheet.nothing))}
  </div>`
}

function tabsHtml(ui, texts) {
  const tab = (name, label) => `<button type="button" class="lp-tab${ui.tab === name ? " lp-tab--on" : ""}" data-tab="${name}">${escapeHtml(label)}</button>`
  return `<div class="lp-tabs">${tab("log", texts.log.title)}${tab("sheet", texts.sheet.title)}</div>`
}

function filteredBlock(state, ui, texts, title, events, readOnly) {
  const rows = byStage(events, texts, (event) => logEntry(state, ui, texts, event, { readOnly }))
  return `<div class="lp-group"><h3>${escapeHtml(title)}</h3>${rows || escapeHtml(texts.sheet.nothing)}</div>`
}

function filteredLog(state, ui, texts, readOnly) {
  const seat = ui.filter
  const player = state.players[seat]
  if (!player) return `<div class="lp-log">${escapeHtml(texts.filter.empty_seat)}</div>`
  const { actions, received } = playerEvents(state, seat)
  return `<div class="lp-log">
    <div class="lp-filter"><b>${seat} ${nameOf(state, seat)}</b>
      <span class="lp-role lp-role--${player.role}" data-role="${player.role}">${escapeHtml(texts.roles[player.role])}</span>
      <span>${escapeHtml(texts.filter[`outcome_${outcomeOf(state, seat)}`])}</span></div>
    ${filteredBlock(state, ui, texts, texts.filter.actions, actions, readOnly)}
    ${filteredBlock(state, ui, texts, texts.filter.received, received, readOnly)}
  </div>`
}

function logPanel(state, ui, texts, { stage, readOnly }) {
  if (ui.filter && stage === "finished") return filteredLog(state, ui, texts, readOnly)
  return `<div class="lp-log">${state.log.map((event) => logEntry(state, ui, texts, event, { readOnly })).join("")}</div>`
}

// A page that only shows the game (another writer leads) has no work panel and nothing to send: the
// seats and the journal stay, dimmed. The `review` of a finished game writes nothing either, but keeps the work
// panel for the summary, wherever the journal stopped, with everything revealed. `silent` leaves out how the sending goes,
// `discardable` offers to delete what a finished game refused.
export function renderScreen(state, typed, texts, hint = "", connection = "saved", { readOnly = false, review = false, silent = readOnly && !review, discardable = false } = {}) {
  const watching = readOnly && !review
  const ui = review ? { ...typed, reveal: true } : typed
  const stage = review ? "finished" : state.stage
  const status = rolesShown(state, ui) ? texts.common.roles_shown : texts.common.roles_hidden
  const problem = !silent && (connection === "offline" || connection === "rejected")
  const dim = watching ? " lp-dim" : ""
  const work = watching ? "" : `<div class="lp-col lp-work" id="lp-work">${STAGE_VIEWS[stage](state, ui, texts)}</div>`
  const discard = discardable ? `<button type="button" class="lp-discard" data-writer="ask_discard">${escapeHtml(texts.writer.discard)}</button>` : ""
  return `<div class="lp-top"><span class="lp-status${problem ? " lp-status--bad" : ""}" role="status">${silent ? "" : escapeHtml(texts.connection[connection])}</span>${discard}<span class="lp-meta">${escapeHtml(status)}</span></div>
    <div class="lp-steps${dim}">${stripHtml(state, texts)}</div>
    <div class="lp-main${watching ? " lp-main--read-only" : ""}${dim}">
      <div class="lp-col" data-scroll="seats">${SEATS.map((seat) => seatHtml(state, ui, texts, seat, readOnly)).join("")}</div>
      ${work}
      <div class="lp-col" data-scroll="${ui.tab}">${tabsHtml(ui, texts)}${ui.tab === "sheet" ? renderSheet(state, ui, texts) : logPanel(state, ui, texts, { stage, readOnly })}</div>
    </div>
    ${hint ? `<div class="lp-flash" role="status">${escapeHtml(hint)}</div>` : ""}`
}
