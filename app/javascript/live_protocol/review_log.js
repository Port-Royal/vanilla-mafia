// The live protocol of a finished game on the protocol form, read-only: the log by stage, with the
// records of one chosen player highlighted, beside the summary of that player or of the whole game.
// The judge reviews the game here, so the roles and the night's secrets are always shown.
import { byStage, escapeHtml } from "live_protocol/html"
import { playerEvents } from "live_protocol/player_events"
import { gameSummary, playerSummary } from "live_protocol/player_summary"
import { logEntry } from "live_protocol/screen"
import { renderGameSummary, renderPlayerSummary } from "live_protocol/summary_view"

const REVIEW_UI = { reveal: true }
const SEATS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

// Every record the player made or that names them: the same ones as the player's filter on the live screen.
function hitsOf(state, seat) {
  if (seat === null) return new Set()
  const { actions, received } = playerEvents(state, seat)
  return new Set([...actions, ...received])
}

function summaryHtml(state, texts, seat) {
  return seat === null ? renderGameSummary(gameSummary(state), texts) : renderPlayerSummary(playerSummary(state, seat), texts)
}

export function renderReviewBody(state, texts, seat) {
  const hits = hitsOf(state, seat)
  const entry = (event) => logEntry(state, REVIEW_UI, texts, event, { readOnly: true, hit: hits.has(event) })
  return `<div class="lp-log">${byStage(state.log, texts, entry)}</div>${summaryHtml(state, texts, seat)}`
}

function pickerHtml(state, texts) {
  const options = SEATS.filter((seat) => state.players[seat])
    .map((seat) => `<option value="${seat}">${seat}. ${escapeHtml(state.players[seat].name)}</option>`)
  return `<label class="lp-review-pick">${escapeHtml(texts.review.pick)}
    <select class="vm-input vm-input--sm w-auto"><option value="">${escapeHtml(texts.review.nobody)}</option>${options.join("")}</select></label>`
}

export function renderReview(state, texts) {
  return `${pickerHtml(state, texts)}<div class="lp-review-body">${renderReviewBody(state, texts, null)}</div>`
}
