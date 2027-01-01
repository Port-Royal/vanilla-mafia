// One writer per game: the journal is written by one browser or one MafHost device at a time. A browser is
// known by a random id kept per game in localStorage, next to the send queue it owns, so a reload or another
// tab of the same browser is the same writer. Of those tabs only the one that has the queue writes. The writer comes from the server as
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

// The judge actions still in the queue: what is lost when another writer took the game. With the server's journal at
// hand, those it shows as done are left out: only their answer was lost.
export function droppedActions(items, journal = null) {
  const actions = new Set()
  const saved = new Set(journal?.map((event) => event.client_id))
  items.forEach((item) => {
    if (item.type === "post") item.events.filter((event) => !saved.has(event.client_id)).forEach((event) => actions.add(event.action_id))
    if (item.type === "delete" && (!journal || journal.some((event) => event.action_id === item.actionId))) actions.add(item.actionId)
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

// The banner's button opens the dialog: off while a take over is on its way.
const takeOverButton = (style, label, taking) =>
  `<button type="button" class="vm-btn ${style}" data-writer="take_over"${taking ? " disabled" : ""}>${escapeHtml(label)}</button>`

function readOnlyBanner(writer, texts, options, taking) {
  const values = { device: writer.device, user: writer.user, time: clock(writer.claimed_at, options) }
  const title = fill(writer.kind === "api_token" ? texts.read_only_api : texts.read_only_web, values)
  return `<div class="lp-writer" role="status">${PHONE_ICON}
    <div class="lp-writer-text"><span class="lp-writer-title">${title}</span><span class="lp-writer-hint">${escapeHtml(texts.read_only_hint)}</span></div>
    ${takeOverButton("vm-btn--primary", texts.take_over, taking)}
  </div>`
}

// A finished game has no writer to name and cannot be taken over.
const finishedBanner = (texts) =>
  `<div class="lp-writer" role="status"><span class="lp-writer-title">${escapeHtml(texts.take_over_finished)}</span></div>`

// Another tab of this browser has the recording: nothing is lost by going on here, so the button asks nothing.
function elsewhereBanner(texts, taking) {
  return `<div class="lp-writer" role="status">
    <div class="lp-writer-text"><span class="lp-writer-title">${escapeHtml(texts.here.moved)}</span><span class="lp-writer-hint">${escapeHtml(texts.read_only_hint)}</span></div>
    <button type="button" class="vm-btn vm-btn--primary" data-writer="here"${taking ? " disabled" : ""}>${escapeHtml(texts.here.take_back)}</button>
  </div>`
}

function countText(name, count, texts, locale) {
  const form = texts[`${name}_${new Intl.PluralRules(locale).select(count)}`] ?? texts[`${name}_other`]
  return fill(form, { count })
}

// Another tab took the recording, but not these actions: the storage had not taken them.
const droppedNotice = (count, texts, { locale }) =>
  `<div class="lp-writer lp-writer--lost" role="alert"><span class="lp-writer-hint">${countText("dropped", count, texts, locale)}</span></div>`

function lostBanner({ writer, dropped }, texts, options, { taking, finished }) {
  const title = fill(texts.lost, { writer: writerName(writer, texts), time: clock(writer.claimed_at, options) })
  const hint = dropped > 0 ? `<span class="lp-writer-hint">${countText("dropped", dropped, texts, options.locale)}</span>` : ""
  const next = finished ? `<span class="lp-writer-hint">${escapeHtml(texts.take_over_finished)}</span>` : `<div>${takeOverButton("vm-btn--danger", texts.take_back, taking)}</div>`
  return `<div class="lp-writer lp-writer--lost" role="alert"><span class="lp-writer-title">${title}</span>${hint}
    ${next}
  </div>`
}

// While the take over is on its way both buttons are off: the request cannot be called back. A disabled button
// takes no focus, so the dialog itself does. A failure is told in the dialog; a finished game cannot be taken over
// whatever the judge tries, so it offers only to close.
function takeOverDialog(writer, texts, { taking, error, announce }) {
  const busy = taking ? ' aria-busy="true"' : ""
  const disabled = taking ? " disabled" : ""
  const label = taking ? `<span class="vm-spinner" aria-hidden="true"></span>${escapeHtml(texts.taking_over)}` : escapeHtml(texts.take_over)
  const confirm = error === "finished" ? "" : `<button type="button" class="vm-btn vm-btn--primary" data-writer="confirm"${disabled}${busy}>${label}</button>`
  const alert = error ? `<div id="lp-dialog-error" class="lp-dialog-error"${announce ? ' role="alert"' : ""}>${escapeHtml(texts[`take_over_${error}`])}</div>` : ""
  return `<div class="lp-dialog-backdrop"><div class="lp-dialog vm-panel vm-panel--raised" role="dialog" aria-modal="true" aria-labelledby="lp-dialog-title"${error ? ' aria-describedby="lp-dialog-error"' : ""}${busy} tabindex="-1">
    <h2 id="lp-dialog-title">${escapeHtml(texts.confirm_title)}</h2>
    <p>${fill(texts.confirm_text, { writer: writerName(writer, texts) })}</p>
    ${alert}<div class="lp-dialog-actions"><button type="button" class="vm-btn vm-btn--ghost" data-writer="cancel"${disabled}>${escapeHtml(texts.cancel)}</button>${confirm}</div>
  </div></div>`
}

// Asks before the actions a finished game refused are deleted from the browser, for good.
export function discardDialog(count, texts, locale) {
  return `<div class="lp-dialog-backdrop"><div class="lp-dialog vm-panel vm-panel--raised" role="dialog" aria-modal="true" aria-labelledby="lp-dialog-title" aria-describedby="lp-dialog-text" tabindex="-1">
    <h2 id="lp-dialog-title">${escapeHtml(texts.discard_title)}</h2>
    <p id="lp-dialog-text">${countText("discard_text", count, texts, locale)}</p>
    <div class="lp-dialog-actions"><button type="button" class="vm-btn vm-btn--ghost" data-writer="keep">${escapeHtml(texts.cancel)}</button><button type="button" class="vm-btn vm-btn--danger" data-writer="discard">${escapeHtml(texts.discard_confirm)}</button></div>
  </div></div>`
}

function bannerHtml({ writer, finished, lost, elsewhere, taking }, texts, options) {
  if (lost) return lostBanner(lost, texts, options, { taking, finished })
  if (finished) return finishedBanner(texts)
  return elsewhere ? elsewhereBanner(texts, taking) : readOnlyBanner(writer, texts, options, taking)
}

// What the page shows above the console: nothing while it writes or reviews a finished game; who leads while it only shows; the alert
// after another writer took the game from it; that another tab records (`elsewhere`), with how many actions it did not get (`dropped`); that the game is finished; and the confirmation of a take over,
// busy while it is on its way (`taking`) and with the reason it failed (`error`: offline, finished, failed or
// unread), as an alert only when `announce`: a screen reader would read the failure again on every rebuild.
export function writerHtml({ writer, readOnly, finished = false, review = false, lost, elsewhere = false, dropped = 0, confirming, taking = false, error = null, announce = true }, texts, options) {
  const notice = dropped > 0 ? droppedNotice(dropped, texts, options) : ""
  if (!readOnly || (review && !lost)) return notice
  // The game is still this browser's: another tab changed the journal, so nobody took it.
  const said = lost?.here ? { ...texts, ...texts.here } : texts
  return notice + bannerHtml({ writer, finished, lost, elsewhere, taking }, said, options) + (confirming ? takeOverDialog(writer, said, { taking, error, announce }) : "")
}
