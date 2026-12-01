// Markup for the summaries of player_summary.js. The texts are those of the live protocol screen.
import { coloredSeat, escapeHtml, fill, stageLabel } from "live_protocol/html"

const WILL_PARTS = ["sheriff", "wheel", "red", "black"]

const seatList = (seats) => seats.map(({ seat, role }) => coloredSeat(seat, role)).join(", ")
const line = (label, body) => `<div class="lp-line"><b>${escapeHtml(label)}</b> ${body}</div>`
const note = (text) => `<span class="lp-note">${escapeHtml(text)}</span>`
const group = (title, body, texts) => `<div class="lp-group"><h3>${escapeHtml(title)}</h3>${body || escapeHtml(texts.sheet.nothing)}</div>`

// The zero circle stands apart from the days that count.
function dayHeading(day, texts) {
  const label = stageLabel({ day_number: day }, texts)
  return `<h4 class="lp-stage${day === 0 ? " lp-stage--zero" : ""}">${escapeHtml(label)}</h4>`
}

// What an item says besides its seats: the round of a vote, the role claimed, a check's result, a will's part.
function itemHtml(item, texts) {
  const notes = [
    item.round && texts.sheet[`round_${item.round}`],
    item.auto && texts.summary.auto,
    item.claim && texts.log[`claim_${item.claim}`],
    item.result && texts.sheet[`check_${item.result}`],
    item.part && texts.leaving[item.part]
  ].filter(Boolean).map(note)
  return [seatList(item.seats), ...notes].filter(Boolean).join(" ")
}

function sideHtml(days, side, texts) {
  const rows = days.filter((day) => day[side].length).map((day) => dayHeading(day.day, texts) + day[side]
    .map(({ kind, items }) => line(texts.summary[`${side}_${kind}`], items.map((item) => itemHtml(item, texts)).join("; ")))
    .join(""))
  return group(texts.summary[`${side}_title`], rows.join(""), texts)
}

function departureText(left, texts) {
  const how = [texts.out[left.reason], left.sanction && texts.summary[`sanction_${left.sanction}`]].filter(Boolean).join(" ")
  return fill(texts.summary.left, { how, when: stageLabel(left, texts) })
}

function willCard(will, texts) {
  if (!will) return ""
  const rows = WILL_PARTS.filter((part) => will[part].length).map((part) => line(texts.leaving[part], seatList(will[part])))
  if (will.plan) rows.push(line(texts.leaving.plan, escapeHtml(will.plan)))
  return `<div class="lp-card"><h3>${escapeHtml(texts.summary.will)}</h3>${rows.join("")}</div>`
}

export function renderPlayerSummary(summary, texts) {
  const { seat, role } = summary
  const outcome = summary.outcome ? ` <span>${escapeHtml(texts.filter[`outcome_${summary.outcome}`])}</span>` : ""
  const left = summary.left ? departureText(summary.left, texts) : escapeHtml(texts.summary.stayed)
  const head = `<div class="lp-summary-head">${coloredSeat(seat, role)} <b>${escapeHtml(summary.name)}</b> <span class="lp-role lp-role--${role}" data-role="${role}">${escapeHtml(texts.roles[role])}</span>${outcome}</div>`
  const parts = [head, line(texts.summary.departure, left), willCard(summary.will, texts), sideHtml(summary.days, "made", texts), sideHtml(summary.days, "received", texts)]
  return `<div class="lp-summary" data-summary-seat="${seat}">${parts.join("")}</div>`
}

function roundHtml(round, texts) {
  const votes = round.votes.map(({ seats, voters }) => `${seatList(seats)}: ${voters.length}${voters.length ? ` (${seatList(voters)})` : ""}`).join("; ")
  const outcome = round.outcome ? texts.sheet[`outcome_${round.outcome}`] : ""
  const reason = round.reason ? `: ${texts.sheet[`reason_${round.reason}`]}` : ""
  return line(texts.sheet[`round_${round.round}`], [votes, outcome && note(outcome + reason)].filter(Boolean).join(" "))
}

function gameDayHtml(day, texts) {
  const nominations = day.nominations.map(({ by, seat }) => `${coloredSeat(by.seat, by.role)} → ${coloredSeat(seat.seat, seat.role)}`).join(", ")
  return dayHeading(day.day, texts) + line(texts.summary.nominations, nominations) + day.rounds.map((round) => roundHtml(round, texts)).join("")
}

export function renderGameSummary(summary, texts) {
  const gone = summary.departures.map((left) => `<div class="lp-line">${coloredSeat(left.seat, left.role)} ${escapeHtml(left.name)}: ${departureText(left, texts)}</div>`)
  const days = summary.days.map((day) => gameDayHtml(day, texts))
  return `<div class="lp-summary">${group(texts.summary.departures, gone.join(""), texts)}${group(texts.summary.days, days.join(""), texts)}</div>`
}
