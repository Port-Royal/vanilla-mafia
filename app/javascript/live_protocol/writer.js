// One writer per game: the journal is written by one browser or one MafHost device at a time. A browser is
// known by a random id kept per game in localStorage, next to the send queue it owns, so a reload or another
// tab of the same browser is the same writer. The writer comes from the server as
// { kind: "web" | "api_token", device?, user, claimed_at, released_at?, web_id?, user_id? }.
import { escapeHtml, fill } from "live_protocol/html"

const PHONE_ICON = '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="6" y="2" width="12" height="20" rx="2"></rect><line x1="11" y1="18" x2="13" y2="18"></line></svg>'

// Without storage the id lives as long as the page: the page is a writer of its own.
export function writerId(storage, gameId, random = () => crypto.randomUUID()) {
  const key = `live_protocol_writer_${gameId}`
  try {
    const stored = storage.getItem(key)
    if (stored) return stored
    const id = random()
    storage.setItem(key, id)
    return id
  } catch {
    return random()
  }
}

export const leads = (writer) => Boolean(writer) && !writer.released_at

// The page is `{ webId, userId }`: its browser's id for the game and the signed-in user. The server holds a
// web claim for that user only, since the web id is no secret among judges.
export const isMine = (writer, self) => Boolean(writer) && writer.kind === "web" && writer.web_id === self.webId && writer.user_id === self.userId

// The page writes unless another writer leads.
export const readOnlyFor = (writer, self) => leads(writer) && !isMine(writer, self)

// A write claims a free game only for its last writer, so a game another writer released is claimed
// explicitly before the first write.
export const claimNeeded = (writer, self) => Boolean(writer) && !leads(writer) && !isMine(writer, self)

// The judge actions still in the queue: what is lost when another writer took the game.
export function droppedActions(items) {
  const actions = new Set()
  items.forEach((item) => {
    if (item.type === "post") item.events.forEach((event) => actions.add(event.action_id))
    if (item.type === "delete") actions.add(item.actionId)
  })
  return actions.size
}

export function clock(iso, { hour12, locale, timeZone }) {
  return new Intl.DateTimeFormat(locale, { hour: hour12 ? "numeric" : "2-digit", minute: "2-digit", hour12, timeZone }).format(new Date(iso))
}

// Plain text: the templates escape it when they take it in.
const plain = (template, values) => Object.entries(values).reduce((text, [name, value]) => text.replaceAll(`%{${name}}`, value), template)

export function writerName(writer, texts) {
  return writer.kind === "api_token" ? plain(texts.name_api, { device: writer.device }) : plain(texts.name_web, { user: writer.user })
}

function readOnlyBanner(writer, texts, options) {
  const values = { device: writer.device, user: writer.user, time: clock(writer.claimed_at, options) }
  const title = fill(writer.kind === "api_token" ? texts.read_only_api : texts.read_only_web, values)
  return `<div class="lp-writer" role="status">${PHONE_ICON}
    <div class="lp-writer-text"><span class="lp-writer-title">${title}</span><span class="lp-writer-hint">${escapeHtml(texts.read_only_hint)}</span></div>
    <button type="button" class="vm-btn vm-btn--primary" data-writer="take_over">${escapeHtml(texts.take_over)}</button>
  </div>`
}

function droppedText(count, texts, locale) {
  const form = texts[`dropped_${new Intl.PluralRules(locale).select(count)}`] ?? texts.dropped_other
  return fill(form, { count })
}

function lostBanner({ writer, dropped }, texts, options) {
  const title = fill(texts.lost, { writer: writerName(writer, texts), time: clock(writer.claimed_at, options) })
  const hint = dropped > 0 ? `<span class="lp-writer-hint">${droppedText(dropped, texts, options.locale)}</span>` : ""
  return `<div class="lp-writer lp-writer--lost" role="alert"><span class="lp-writer-title">${title}</span>${hint}
    <div><button type="button" class="vm-btn vm-btn--danger" data-writer="take_over">${escapeHtml(texts.take_back)}</button></div>
  </div>`
}

function takeOverDialog(writer, texts) {
  return `<div class="lp-dialog-backdrop"><div class="lp-dialog vm-panel vm-panel--raised" role="dialog" aria-modal="true" aria-labelledby="lp-dialog-title">
    <h2 id="lp-dialog-title">${escapeHtml(texts.confirm_title)}</h2>
    <p>${fill(texts.confirm_text, { writer: writerName(writer, texts) })}</p>
    <div class="lp-dialog-actions"><button type="button" class="vm-btn vm-btn--ghost" data-writer="cancel">${escapeHtml(texts.cancel)}</button><button type="button" class="vm-btn vm-btn--primary" data-writer="confirm">${escapeHtml(texts.take_over)}</button></div>
  </div></div>`
}

// What the page shows above the console: nothing while it writes; who leads while it only shows; the alert
// after another writer took the game from it; and the confirmation of a take over.
export function writerHtml({ writer, readOnly, lost, confirming }, texts, options) {
  if (!readOnly) return ""
  const banner = lost ? lostBanner(lost, texts, options) : readOnlyBanner(writer, texts, options)
  return banner + (confirming ? takeOverDialog(writer, texts) : "")
}
