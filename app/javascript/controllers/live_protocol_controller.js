import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"
import { decide, replay } from "live_protocol/machine"
import { canDelete, emptyUi, handleKey, keyCode, restorePlayers, reviewKey, stamp, undoGroup } from "live_protocol/console"
import { renderScreen, willPreview } from "live_protocol/screen"
import { applyQueued, PermanentError, SendQueue } from "live_protocol/send_queue"
import { claimNeeded, discardDialog, droppedActions, readOnlyFor, writerHtml, writerId } from "live_protocol/writer"

const FOCUS_TARGETS = { deal_text: "lp-deal-text", pending_text: "lp-pending-text", will_text: "lp-will" }
// Cancel and Escape are off while a take over is on its way, so a request that hangs must not keep the question busy.
const TAKE_OVER_TIMEOUT = 20000
const READ_AGAIN_DELAY = 2000
// The unsent actions wait for the journal, so a read that hangs is given up and repeated.
const READ_TIMEOUT = 20000

const pause = (delay) => new Promise((resolve) => { setTimeout(resolve, delay) })

// Resolves false once the signal aborts.
const aborted = (signal) => new Promise((resolve) => { signal.addEventListener("abort", () => resolve(false)) })

export default class extends Controller {
  static values = {
    players: Array,
    events: Array,
    texts: Object,
    gameId: Number,
    eventsUrl: String,
    afterFinishUrl: String,
    journalUrl: String,
    writerUrl: String,
    writer: String,
    finished: Boolean,
    finishesCount: Number,
    userId: Number,
    hour12: Boolean
  }

  // One writer per game: the page writes unless another writer (a MafHost device or another browser)
  // leads. Then it only shows the journal, read again on every change the judges' channel signals. A finished
  // game is not written either: a page opened on one reviews it. Of the tabs of one browser the last opened writes,
  // and the others only show the journal too, until the judge goes on in one of them.
  connect() {
    this.connection = "saved"
    this.writerId = writerId(window.localStorage, this.gameIdValue)
    this.self = { webId: this.writerId, userId: this.userIdValue }
    this.finishesCount = this.finishesCountValue
    this.finishDropped = false
    this.lost = null
    this.elsewhere = false
    this.behind = false
    this.readAt = 0
    this.events = []
    this.heard = false
    this.confirming = false
    this.taking = false
    this.takeOverError = null
    this.announceError = false
    this.discarding = false
    this.queue = new SendQueue({
      post: (events) => this.request(this.eventsUrlValue, "POST", { events, finishes_count: this.queue.current.finishesCount }),
      remove: (actionId) => this.request(`${this.eventsUrlValue}/${encodeURIComponent(actionId)}`, "DELETE"),
      claim: () => this.claim(),
      storage: window.localStorage,
      storageKey: `live_protocol_queue_${this.gameIdValue}`,
      onStatus: (status, refusal) => this.connectionChanged(status, refusal),
      onClaimDropped: () => { this.claimFirst = true },
      onTaken: () => this.yieldToTab(),
      shown: () => this.shownToTabs,
      sleep: (delay) => this.waitToRepeat(delay),
      ready: () => this.readBeforeSending()
    })
    // Read first: what follows stores a copy of its own.
    const copy = this.queue.shownSince(0)
    this.follow(JSON.parse(this.writerValue || "null"), this.finishedValue)
    const { players, events } = this.openingJournal(copy)
    this.showJournal(players, events)
    this.ui = emptyUi()
    this.tellDroppedFinish()
    this.scroll = {}
    this.onKeydown = this.keydown.bind(this)
    this.onKeyup = this.keyup.bind(this)
    this.onBlur = this.hideRoles.bind(this)
    this.onClick = this.click.bind(this)
    this.onInput = this.input.bind(this)
    this.onStorage = this.storageChanged.bind(this)
    document.addEventListener("keydown", this.onKeydown)
    document.addEventListener("keyup", this.onKeyup)
    window.addEventListener("blur", this.onBlur)
    window.addEventListener("storage", this.onStorage)
    this.element.addEventListener("click", this.onClick)
    this.element.addEventListener("input", this.onInput)
    this.render()
    this.queue.flush()
    this.subscription = createConsumer().subscriptions.create(
      { channel: "LiveProtocolChannel", game_id: this.gameIdValue },
      {
        connected: () => this.subscribed(),
        disconnected: () => this.unmarkSubscribed(),
        received: (data) => this.received(data)
      }
    )
    // Marks a console that is drawn and answers the keys; data-live-protocol-subscribed follows once it also hears
    // the channel: a broadcast made before that is not heard.
    this.element.dataset.liveProtocolConnected = "true"
  }

  // Only a page opened on a finished game got the texts of the review.
  get reviewing() {
    return this.finished && this.finishedValue
  }

  // Shows a game it may not write, with no review: the keys and the send queue are off.
  get watching() {
    return this.readOnly && !this.reviewing
  }

  // A page that only shows a game has nothing to send, unless the game was finished before its last actions got through.
  get silent() {
    return this.watching && this.queue.items.length === 0
  }

  // A finished game refused what is still unsent: it goes out again only if the result is reset, so the judge may delete
  // it. The queue has stopped by then, with nothing on its way.
  get discardable() {
    return this.finished && this.connection === "rejected" && this.refusal.status === 409 && this.queue.items.length > 0
  }

  // Who leads and whether the game is finished, as the server says, decide whether the page may write.
  follow(writer, finished) {
    this.writer = writer
    this.finished = finished
    if (this.lost) return
    if (finished || this.finishOutdated) this.dropFinish()
    const unsent = this.queue.items.length > 0
    this.elsewhere = !this.queue.owned
    this.readOnly = finished || this.elsewhere || readOnlyFor(writer, this.self)
    // Unsent actions left from before mean this page wrote last: the server tells it whether it still may.
    this.claimFirst = claimNeeded(writer, this.self) && !unsent
    // Unsent actions while another writer leads mean it took the game before they reached the server. Those of a
    // finished game stay: the server may have them already, and answers for the rest.
    if (unsent && readOnlyFor(writer, this.self)) this.drop(writer)
  }

  // Under a claim of this browser nobody else writes, so a copy made under it has all that the page was rendered with. One
  // made under an earlier claim, or under that of a writer who released the game since, may lack what others wrote.
  mayBeOlder({ claimedAt = "" }) {
    const claim = this.writer?.claimed_at ?? ""
    return claimedAt < claim || (claimedAt === claim && claimNeeded(this.writer, this.self))
  }

  // The page may be rendered before the last changes of the tab that recorded were saved. Taken for changes of others
  // later, they would cost the judge the unsent actions, so a page that writes goes on from what that tab showed. The
  // players stay those of the page, newer than the copy's if the protocol form changed them, without the roles of an
  // assignment undone since. A finish in the copy counts only while it is unsent: the page shows a game in progress, so a
  // saved one is gone with the result.
  openingJournal(copy) {
    const rendered = { players: this.playersValue, events: this.eventsValue }
    if (!copy || this.readOnly || this.mayBeOlder(copy)) return rendered
    const ids = (events) => applyQueued(events, this.queue.items).events.map((event) => event.client_id).join()
    const events = copy.events.filter((event) => event.kind !== "game_finished")
    if (ids(events) === ids(rendered.events)) return rendered
    const kept = new Set(events.map((event) => event.client_id))
    return { players: restorePlayers(rendered.players, rendered.events.filter((event) => !kept.has(event.client_id))), events }
  }

  // The server's journal with the unsent actions on top.
  showJournal(players, serverEvents) {
    this.journal = { players, events: serverEvents }
    const { events, removed } = applyQueued(serverEvents, this.queue.items)
    this.players = restorePlayers(players, removed)
    this.events = events
    this.queue.persist()
  }

  // What another tab goes on from with no connection, or opens with: nothing once the game is finished and all of it is
  // saved, nor between a loss of the game and the next journal read. `claimedAt`: the last claim known to the page.
  get shownToTabs() {
    if (!this.journal) return null
    const finished = this.finished || this.events.some((event) => event.kind === "game_finished")
    return finished && this.queue.items.length === 0 ? null : { players: this.players, events: this.events, claimedAt: this.writer?.claimed_at }
  }

  // A (re)subscription hears nothing of what changed before it, so the page reads the journal again.
  subscribed() {
    this.element.dataset.liveProtocolSubscribed = "true"
    this.heard = true
    this.behind = true
    this.refresh()
  }

  unmarkSubscribed() {
    delete this.element.dataset.liveProtocolSubscribed
    clearTimeout(this.readAgain)
  }

  disconnect() {
    delete this.element.dataset.liveProtocolConnected
    this.unmarkSubscribed()
    this.subscription.unsubscribe()
    document.removeEventListener("keydown", this.onKeydown)
    document.removeEventListener("keyup", this.onKeyup)
    window.removeEventListener("blur", this.onBlur)
    window.removeEventListener("storage", this.onStorage)
    this.element.removeEventListener("click", this.onClick)
    this.element.removeEventListener("input", this.onInput)
    clearTimeout(this.takeOverDeadline)
  }

  get state() {
    return replay(this.players, this.events)
  }

  send(events) {
    this.behind ||= this.channelLost
    this.claimIfNeeded()
    this.queue.enqueue(events, this.finishesCount)
  }

  // An undone finish must not open the protocol form. The queue may report "saved" at once, so this comes first.
  remove(actionId) {
    this.finishing &&= this.events.some((event) => event.kind === "game_finished")
    this.behind ||= this.channelLost
    this.claimIfNeeded()
    this.queue.enqueueDelete(actionId)
  }

  // A game another writer released is claimed before the first write: a write alone would not win it.
  claimIfNeeded() {
    if (!this.claimFirst) return
    this.claimFirst = false
    this.queue.enqueueClaim()
  }

  // A claim dropped from the queue on its way may still get through: the next write needs no other then. It names the
  // last claim this page knows of: if another writer claimed and released the game since, the server refuses.
  async claim() {
    await this.request(this.writerUrlValue, "POST", { take_over: false, last_claimed_at: this.writer?.claimed_at })
    this.claimFirst = false
  }

  // The channel worked and is down, or silent for longer than its pings allow: after a sleep the page learns that it is
  // down only later. A page whose channel never connected does not wait for it.
  get channelLost() {
    if (!this.heard) return false
    return !this.element.dataset.liveProtocolSubscribed || Boolean(this.subscription.consumer?.connection.monitor.connectionIsStale())
  }

  // What the server did not answer goes out again only after the journal is read.
  async waitToRepeat(delay) {
    this.behind = true
    await pause(delay)
    await this.readBeforeSending()
  }

  // `behind`: the page may have missed changes of the journal. Another tab of this browser may have taken the game back
  // from another writer, and the server takes both tabs for one writer, so the page reads the journal before it writes. A
  // claim does not wait: the server checks it.
  readBeforeSending() {
    return this.behind && this.queue.items[0]?.type !== "claim" ? this.catchUp() : null
  }

  // Reads until the server answers. A page that was left sends what remains with no look at the journal, as it shows none.
  async catchUp() {
    while (this.behind && this.queue.items.length > 0 && this.element.dataset.liveProtocolConnected) {
      await (this.latestRefresh?.reading ? this.latestRefresh.read : this.refresh())
      if (this.latestRefresh.unanswered) {
        this.connectionChanged("offline")
        await pause(READ_AGAIN_DELAY)
      }
    }
  }

  // A network failure or a server error is worth repeating. Anything else the server refused
  // will be refused again, so the queue stops and the screen says so. A refusal naming the writer
  // means another writer took the game, and any other conflict that the game is finished, or was finished and reset since
  // the judge made the finish sent.
  async request(url, method, body = {}) {
    const response = await this.fetchJson(url, method, { ...body, writer_id: this.writerId })
    if (response.ok) {
      // A finish from an earlier visit opens no form, and it may have been saved before the result was reset: the journal
      // says what became of the game.
      if (!this.finished && !this.finishing && this.events.some((event) => event.kind === "game_finished")) this.refused = true
      // The journal being read may be older than this write, which may have claimed the game.
      if (this.refused || this.latestRefresh?.pending) this.refresh()
      return
    }
    if (response.status >= 500) throw new Error(`Server error: ${response.status}`)
    if (response.status !== 409) throw new PermanentError(response.status)
    const refusal = await response.json().catch(() => null)
    if (refusal && refusal.writer) this.lose(refusal.writer)
    else this.refusedByFinished(refusal)
    throw new PermanentError(response.status, refusal)
  }

  // Until the journal is read, the page is out of step with the server, even if the result is reset by then. A
  // finish made after the reset stays, unless it is what was refused: it goes out once the journal shows the game in
  // progress, after the refused action.
  refusedByFinished(refusal) {
    this.refused = true
    if (!this.queue.finishWaiting || !this.oldFinish(refusal)) this.dropFinish()
    this.refresh()
  }

  // The game was finished without the finish of this page, if any: what is sent after a reset must not open the form.
  dropFinish() {
    this.finishDropped ||= this.queue.finish !== undefined
    this.queue.dropFinish()
    this.finishing = false
  }

  // The game was finished and its result reset since the judge made the unsent finish: the server would refuse it. One
  // stored before the finishes were counted has no number and never counts as outdated.
  get finishOutdated() {
    return this.queue.finish?.finishesCount < this.finishesCount
  }

  // Late news, or a late refusal, of a finish the page knew of when the judge made the unsent one: that one is valid
  // still. With no number on either side nothing tells the two apart, and the news counts.
  oldFinish(news) {
    return this.queue.finish.finishesCount >= news?.finishes_count
  }

  // A page that goes on writing says why the finish is gone. On a finished or a lost game the banner tells enough, and
  // a judge who has finished the game again since needs no telling.
  tellDroppedFinish() {
    if (this.finishDropped && !this.readOnly && !this.queue.finish) this.hint = this.textsValue.errors.finish_outdated
    this.finishDropped = false
  }

  fetchJson(url, method = "GET", body = null, signal = undefined) {
    const token = document.querySelector("meta[name='csrf-token']")?.content
    return fetch(url, {
      method,
      headers: { "Content-Type": "application/json", Accept: "application/json", "X-CSRF-Token": token },
      body: body && JSON.stringify(body),
      signal
    })
  }

  // A page that writes knows its own changes: it reads the journal only to stop once the game is finished or, after a
  // (re)subscription, was taken by another writer, and again when more news comes before that answer, after a refusal,
  // which may be a reset of the result, or on a claim it did not know of, its own first one too. A finish heard of
  // while this page's own is not on its way ends the game here too, even if the journal cannot be read: it is another's, or
  // this page's own, saved before its retry was refused.
  // News of an older finish leaves it alone.
  received(data) {
    if (data.scope === "writer") this.writerChanged(data.writer)
    else if (data.scope === "journal" && data.finished && this.queue.finishWaiting && !this.oldFinish(data)) this.refusedByFinished()
    else if (data.scope === "journal" && (this.readOnly || data.finished || this.refused || this.latestRefresh?.pending)) this.refresh()
  }

  writerChanged(writer) {
    if (this.readOnly) {
      this.refresh()
      return
    }
    if (readOnlyFor(writer, this.self)) this.lose(writer)
    // The journal being read may be older than this news. A claim the page did not know of may follow one it missed.
    else if (this.latestRefresh?.pending || writer.claimed_at !== this.writer?.claimed_at) this.refresh()
  }

  // Another writer took the game: the page says so at once and then shows the server's journal. The
  // channel and a refused write in flight can both tell of one take over: the first one counts.
  lose(writer) {
    if (this.lost) return
    this.drop(writer)
    this.render()
    this.refresh()
  }

  // Unsent actions were never part of the journal and the new writer has moved on from the server's
  // one, so they go, a finish too: it must not open the form. A page that only shows has nothing unsent from here on.
  // `here`: nobody took it, another tab of this browser changed the journal.
  drop(writer, journal = null) {
    const here = !readOnlyFor(writer, this.self) && !claimNeeded(writer, this.self)
    this.lost = { writer, dropped: droppedActions(this.queue.items, journal), here }
    // The page still shows what is dropped: not for other tabs.
    this.journal = null
    this.queue.discard()
    this.finishing = false
    this.writer = writer
    this.readOnly = true
    this.ui = emptyUi()
    this.hint = ""
  }

  storageChanged(event) {
    if (event.key === this.queue.tabKey) this.yieldToTab()
  }

  // Another tab of this browser has the queue now, with every unsent action of this one that the storage took: this page
  // only shows the game, and tells how many it did not take (the queue's `unstored`).
  // The storage tells of it at once, except to a page that slept, so the page also looks before it acts. A page that lost
  // the game to another writer goes on telling that. Says whether the page stopped.
  yieldToTab() {
    if (this.queue.owned || this.elsewhere || this.lost) return false
    this.queue.discard()
    this.finishing = false
    this.discarding = false
    this.connection = "saved"
    this.ui = { ...emptyUi(), tab: this.ui.tab }
    this.hint = ""
    this.follow(this.writer, this.finished)
    // The queue of a page that was left goes on sending, but there is no page to show.
    if (this.element.dataset.liveProtocolConnected) {
      this.render()
      this.refresh()
    }
    return true
  }

  // Takes the recording from the other tab, along with what it has not sent, so nothing is lost and there is nothing to
  // ask. The journal is read first. Without an answer the page goes on from what the other tab showed, or from the journal
  // it has read itself since, as the judge must be able to record offline, and reads the journal before it sends.
  async recordHere() {
    this.taking = true
    this.render()
    this.queue.take()
    const read = await this.refresh()
    this.taking = false
    if (!read) {
      this.behind = true
      this.follow(this.writer, this.finished)
      const copy = this.queue.shownSince(this.readAt)
      // With no claim in the copy its tab had just made the first one: nothing is known to be newer.
      const { players, events } = !copy || copy.claimedAt < this.writer?.claimed_at ? this : copy
      this.showJournal(players, events)
    }
    this.queue.flush()
    this.render()
  }

  get claiming() {
    return this.queue.current?.type === "claim"
  }

  // Another writer took the game from this page and the channel's news of it was missed. One that released the game
  // since took it too, as the server refuses the next write, unless the page is to claim the game before that write.
  // The answer to a claim on its way tells more than a journal that may be older.
  takenBy(writer) {
    if (this.readOnly || this.claiming) return false
    const claims = this.claimFirst || this.queue.items.some((item) => item.type === "claim")
    return readOnlyFor(writer, this.self) || (claimNeeded(writer, this.self) && !claims)
  }

  // The journal of a game in progress is not the one this page writes on: others wrote while it was away, and the game is
  // free again or back with this browser. What the finished game refused is no sign of that, nor is an answer that may be
  // older than the claim on its way.
  movedOn(journal) {
    if (this.readOnly || journal.finished || this.refused || this.claiming) return false
    const ids = (events) => events.map((event) => event.client_id).join()
    return ids(applyQueued(journal.events, this.queue.items).events) !== ids(this.events)
  }

  // The journal as the server has it. A page that lost the game stays read-only until it takes it back, and a page
  // that only shows a game stays so once the game is finished: nobody leads it then, but the server refuses writes.
  // Only the latest read counts: an older answer arriving late would show an older journal. Says whether the
  // journal that counts was read: a read overtaken by a newer one answers with that one. The journal of a page that
  // writes is ahead of the server's, so it takes the answer only when the game was finished elsewhere, refused a write,
  // was taken by another writer, when its unsent finish is outdated, or when others wrote to it: then what is unsent goes,
  // as it does with a lost game.
  refresh() {
    clearTimeout(this.readAgain)
    const ticket = { pending: true, reading: true, at: Date.now() }
    this.latestRefresh = ticket
    ticket.read = this.readJournal(ticket)
    return ticket.read
  }

  async readJournal(ticket) {
    const journal = await this.fetchJournal()
    this.yieldToTab()
    if (ticket !== this.latestRefresh) return this.latestRefresh.read
    // Read of its own finish, the page goes on with the old number: one made again before the page knows of a reset must
    // not count as made after it.
    if (journal && !this.finishedHere(journal)) this.finishesCount = journal.finishes_count ?? this.finishesCount
    // A claim on its way may be newer than this answer: once it is settled, the journal is read again.
    ticket.undecided = ticket.pending = this.claiming
    ticket.reading = false
    ticket.unanswered = journal === undefined
    if (ticket.unanswered) this.readLater()
    else this.behind &&= this.claiming
    if (!journal) return false
    const movedOn = this.movedOn(journal)
    // What was loaded from the storage was recorded on a newer journal than the page shows, so it stays on top of this one.
    const outdated = movedOn && this.queue.added
    if (this.takenBy(journal.writer) || (outdated && droppedActions(this.queue.items, journal.events) > 0)) this.drop(journal.writer, journal.events)
    else if (outdated) this.queue.discard()
    if (!this.readOnly) {
      if (journal.finished ? this.finishedHere(journal) : !this.refused && !movedOn && !this.finishOutdated) {
        if (!this.claiming) this.writer = journal.writer
        this.queue.persist()
        return true
      }
      if (journal.finished || movedOn) {
        this.ui = { ...emptyUi(), tab: this.ui.tab }
        this.hint = ""
      }
    }
    this.refused = false
    this.follow(journal.writer, journal.finished)
    this.readAt = ticket.at
    this.showJournal(journal.players, journal.events)
    this.tellDroppedFinish()
    // The player chosen in a review goes with it.
    if (!this.reviewing) this.ui = { ...this.ui, filter: null }
    // A refusal by the finished game is over once the page may write and has nothing left to send.
    if (!this.readOnly && this.queue.items.length === 0) this.connection = "saved"
    // A page that writes has no question to ask, nor is there a finished game to take over: one left open, or failed,
    // must not come back with a later loss.
    if (!this.readOnly || this.finished) {
      this.confirming = false
      this.takeOverError = null
    }
    if (!this.discardable) this.discarding = false
    this.render()
    // What a finished game refused goes out again once its result is reset. With nothing unsent there is nothing to
    // report as saved either: after a refused finish that would open the protocol form.
    if (!this.readOnly && this.queue.items.length > 0) this.queue.flush()
    return true
  }

  // This page's own finish reached the journal: it opens the protocol form once the answer comes, so the console stays
  // until then. A finish the journal of a finished game does not have is late: the game was finished elsewhere.
  finishedHere(journal) {
    const saved = new Set(journal.events.map((event) => event.client_id))
    return this.finishing && this.events.some((event) => event.kind === "game_finished" && saved.has(event.client_id))
  }

  // Null when the server refuses, undefined when it did not answer or failed: only that is worth repeating.
  async fetchJournal() {
    try {
      const response = await this.fetchJson(this.journalUrlValue, "GET", null, AbortSignal.timeout(READ_TIMEOUT))
      if (response.ok) return await response.json()
      return response.status >= 500 ? undefined : null
    } catch {
      return undefined
    }
  }

  // With the channel down the next subscription reads the journal.
  readLater() {
    if (!this.element.dataset.liveProtocolSubscribed) return
    this.readAgain = setTimeout(() => this.refresh(), READ_AGAIN_DELAY)
  }

  // The question stays open and busy until the page may write: after the take over and the journal read that
  // follows it, or once the channel's news made the page the writer. A failure is told in the question, and
  // trying again is safe: a page that leads already only reads the journal again. Both answers together get
  // TAKE_OVER_TIMEOUT.
  async takeOver() {
    const attempt = new AbortController()
    this.takeOverDeadline = setTimeout(() => attempt.abort(), TAKE_OVER_TIMEOUT)
    try {
      await this.takeOverWithin(attempt.signal)
    } finally {
      clearTimeout(this.takeOverDeadline)
    }
  }

  async takeOverWithin(signal) {
    this.taking = true
    this.render()
    this.focusWriter("[role='dialog']")
    const lostBefore = this.lost
    const taken = readOnlyFor(this.writer, this.self) || claimNeeded(this.writer, this.self)
    let response
    try {
      response = await this.fetchJson(this.writerUrlValue, "POST", { writer_id: this.writerId, take_over: true }, signal)
    } catch {
      this.takeOverFailed("offline")
      return
    }
    if (!response.ok) {
      // A take over is never refused for another writer, so a conflict means a finished game.
      this.takeOverFailed(response.status === 409 ? "finished" : "failed")
      return
    }
    this.hint = ""
    // The channel's news of the take over can come before this answer: the page then read the journal
    // and writes already, and reading it again would undo the keys pressed since. Another writer may
    // also have taken the game again since: that loss stands.
    if (!this.readOnly || this.lost !== lostBefore) {
      this.takeOverDone()
      return
    }
    // A page that was left takes the queue from no other.
    if (!this.element.dataset.liveProtocolConnected) return
    // A page that only shows has nothing unsent: the queue went when the game was lost, so nothing is
    // left to report as refused either.
    this.lost = null
    this.ui = emptyUi()
    this.connection = "saved"
    // What another tab had not sent when the game was lost goes, and the judge is told, as on any loss. What a tab recorded
    // after it had taken the game back stays.
    this.queue.take()
    if (taken && this.queue.items.length > 0) this.drop(this.writer)
    if (await Promise.race([this.refresh(), aborted(signal)])) this.takeOverDone()
    else this.takeOverFailed("unread")
  }

  takeOverDone() {
    this.taking = false
    this.confirming = false
    this.render()
  }

  // The channel's news may have made the page the writer before a failed answer: the take over went through.
  // The failure is announced once: renders after this one show it without the alert role.
  takeOverFailed(error) {
    if (!this.readOnly) {
      this.takeOverDone()
      return
    }
    this.taking = false
    this.takeOverError = error
    this.announceError = true
    this.render()
    this.announceError = false
    this.focusWriter(`[data-writer='${error === "finished" ? "cancel" : "confirm"}']`)
  }

  // Nothing is called back while a take over is on its way: the request is out already.
  writerAction(action) {
    if (this.taking) return
    if (["ask_discard", "keep", "discard"].includes(action)) {
      this.discardAction(action)
      return
    }
    if (action === "here") {
      this.recordHere()
      return
    }
    this.takeOverError = null
    if (action === "confirm") {
      this.takeOver()
      return
    }
    this.confirming = action === "take_over"
    this.render()
  }

  // The question opens on the way out, so that a key held down deletes nothing.
  discardAction(action) {
    this.discarding = action === "ask_discard"
    if (action === "discard") this.discardRefused()
    this.render()
    this.focusWriter(this.discarding ? "[data-writer='keep']" : "[data-writer='ask_discard']")
  }

  // The page shows the journal as the server has it and stays: nothing was saved that would open the protocol form.
  discardRefused() {
    this.queue.discard()
    this.connection = "saved"
    this.showJournal(this.journal.players, this.journal.events)
  }

  connectionChanged(status, refusal = null) {
    this.connection = status
    this.refusal = refusal
    if (status === "saved" && this.finishing) {
      window.location.assign(this.afterFinishUrlValue)
      return
    }
    // The claim a journal's answer waited for has failed for good, undone or refused: nothing else reads the journal.
    if (["saved", "rejected"].includes(status) && this.latestRefresh?.undecided) this.refresh()
    this.renderStatus()
  }

  // A finished game refuses the unsent actions again after a reload, so "rejected" is then told in other words. They
  // stay in the queue until the result is reset or the judge deletes them. With none left a reload does help: a refused
  // finish is dropped. A conflict with another writer leaves none either.
  get texts() {
    const texts = this.textsValue
    if (this.refusal?.status !== 409 || droppedActions(this.queue.items) === 0) return texts
    return { ...texts, connection: { ...texts.connection, rejected: texts.connection.rejected_finished } }
  }

  // Rebuilding the screen would take the cursor out of the field the judge is typing in. A finished game has no such
  // field, and its refusal adds a button.
  renderStatus() {
    if (this.discardable) {
      this.render()
      return
    }
    const badge = this.element.querySelector(".lp-status")
    if (!badge) return
    badge.textContent = this.silent ? "" : this.texts.connection[this.connection]
    badge.classList.toggle("lp-status--bad", !this.silent && ["offline", "rejected"].includes(this.connection))
  }

  // What a key does: a review takes only the keys that write nothing.
  pressed(key) {
    return this.reviewing ? reviewKey(this.ui, key) : handleKey(this.ui, this.state, key)
  }

  keydown(event) {
    if (this.yieldToTab()) return
    if (this.discarding) {
      if (event.code === "Escape") this.writerAction("keep")
      return
    }
    if (this.watching) {
      if (this.confirming && event.code === "Escape") this.writerAction("cancel")
      return
    }
    if (event.target.matches?.("input")) {
      this.keydownInField(event)
      return
    }
    const key = { code: event.code, shift: event.shiftKey, ctrl: event.ctrlKey || event.metaKey, repeat: event.repeat }
    if (event.altKey) return
    const before = this.ui
    const result = this.pressed(key)
    if (result.ui === before && !result.action && !result.undo && !result.hint && !result.focus) return
    event.preventDefault()
    this.apply(result)
  }

  keydownInField(event) {
    const { id } = event.target
    if (event.code === "Escape") {
      event.preventDefault()
      if (id === "lp-pending-text") this.apply({ ui: { ...this.ui, pending: null } })
      else event.target.blur()
      return
    }
    if (keyCode(event.code) !== "Enter") return
    event.preventDefault()
    if (id === "lp-pending-text") {
      const text = event.target.value
      this.apply({ ui: { ...this.ui, pending: null }, ...(text.trim() ? { action: { type: this.ui.pending.type, text } } : {}) })
    } else {
      event.target.blur()
      this.apply(this.pressed({ code: "Enter", shift: false, ctrl: false, repeat: false }))
    }
  }

  keyup(event) {
    if (event.code === "KeyH") this.hideRoles()
  }

  hideRoles() {
    if (!this.ui.reveal) return
    this.ui = { ...this.ui, reveal: false }
    this.render()
  }

  input(event) {
    if (event.target.id === "lp-will") {
      this.ui = { ...this.ui, will: { ...this.ui.will, text: event.target.value } }
      this.element.querySelector("#lp-will-preview").textContent = willPreview(this.ui.will, this.textsValue)
    } else if (event.target.id === "lp-deal-text") {
      this.ui = { ...this.ui, deal: { ...this.ui.deal, text: event.target.value } }
    }
  }

  click(event) {
    if (this.yieldToTab()) return
    const writer = event.target.closest("[data-writer]")
    if (writer) {
      this.writerAction(writer.dataset.writer)
      return
    }
    const tab = event.target.closest("[data-tab]")
    if (tab) {
      this.ui = { ...this.ui, tab: tab.dataset.tab }
      this.render()
      return
    }
    if (this.watching) return
    const cancel = event.target.closest("[data-cancel]")
    if (cancel) {
      event.preventDefault()
      this.apply({ ui: this.ui, action: { type: cancel.dataset.cancel, seats: [Number(cancel.dataset.cancelSeat)] } })
      return
    }
    const remove = event.target.closest("[data-delete]")
    if (remove) {
      this.deleteAction(remove.dataset.delete)
      return
    }
    const button = event.target.closest("[data-code]")
    if (button) {
      this.apply(this.pressed({ code: button.dataset.code, shift: button.dataset.shift === "true", ctrl: false, repeat: false }))
      return
    }
    const seat = event.target.closest("[data-seat]")
    if (seat) this.clickSeat(Number(seat.dataset.seat))
  }

  clickSeat(seat) {
    const { state } = this
    // An actor named for the speech that ends does not follow into the next one.
    if (!this.reviewing && state.stage === "speech" && !this.ui.pending) {
      this.apply({ ui: { ...this.ui, actor: null }, action: { type: "set_speaker", seats: [seat] } })
      return
    }
    this.apply(this.pressed({ code: `Digit${seat % 10}`, shift: false, ctrl: false, repeat: false }))
  }

  apply(result) {
    const { leaver } = this
    this.ui = result.ui
    this.hint = result.hint ? this.textsValue.errors[result.hint] : ""
    if (result.undo) this.undo()
    if (result.action) this.perform(result.action)
    if (this.leaver !== leaver) this.dropWill()
    this.render(result.focus)
  }

  // The will being put together belongs to one leaving player. It stays until the machine saves it,
  // so a refused will can be corrected, and goes once that player's speech is over, however it ended.
  get leaver() {
    return this.state.leaving[0]
  }

  dropWill() {
    this.ui = { ...this.ui, will: emptyUi().will }
  }

  perform(action) {
    const { events, error } = decide(this.state, action)
    if (error) {
      this.hint = this.textsValue.errors[error]
      return
    }
    const stamped = stamp(events, () => crypto.randomUUID())
    this.events = [...this.events, ...stamped]
    this.finishing = stamped.some((event) => event.kind === "game_finished")
    if (action.type === "will") this.dropWill()
    this.send(stamped)
  }

  undo() {
    const group = undoGroup(this.events)
    if (!group) return
    this.events = group.kept
    this.players = restorePlayers(this.players, group.removed)
    this.remove(group.actionId)
  }

  deleteAction(actionId) {
    if (!canDelete(this.events, actionId)) {
      this.hint = this.textsValue.errors.cannot_delete
      this.render()
      return
    }
    this.players = restorePlayers(this.players, this.events.filter((event) => event.action_id === actionId))
    this.events = this.events.filter((event) => event.action_id !== actionId)
    this.remove(actionId)
    this.hint = ""
    this.render()
  }

  render(focus) {
    this.saveScroll()
    const view = {
      writer: this.writer, readOnly: this.readOnly, finished: this.finished, review: this.reviewing, lost: this.lost, elsewhere: this.elsewhere && !readOnlyFor(this.writer, this.self), dropped: this.elsewhere ? this.queue.unstored.size : 0, confirming: this.confirming, taking: this.taking, error: this.takeOverError, announce: this.announceError
    }
    const kept = this.writerFocus()
    const clock = { hour12: this.hour12Value, locale: document.documentElement.lang || undefined }
    this.element.innerHTML = writerHtml(view, this.textsValue.writer, clock)
      + (this.discarding ? discardDialog(droppedActions(this.queue.items), this.textsValue.writer, clock.locale) : "")
      + renderScreen(this.state, this.ui, this.texts, this.hint, this.connection, { readOnly: this.readOnly, review: this.reviewing, silent: this.silent, discardable: this.discardable })
    this.restoreScroll()
    if (kept) this.focusWriter(kept)
    const field = this.fieldToFocus(focus)
    if (field) {
      field.focus()
      field.setSelectionRange(field.value.length, field.value.length)
    }
  }

  // Every render replaces the panels, so their scroll offsets are kept by name: the seat list,
  // and each tab of the side panel on its own.
  saveScroll() {
    this.element.querySelectorAll("[data-scroll]").forEach((panel) => { this.scroll[panel.dataset.scroll] = panel.scrollTop })
  }

  restoreScroll() {
    this.element.querySelectorAll("[data-scroll]").forEach((panel) => { panel.scrollTop = this.scroll[panel.dataset.scroll] ?? 0 })
  }

  // Rebuilding the banner and the question takes the focus out of them: it goes back to the same control.
  writerFocus() {
    const active = document.activeElement
    if (!this.element.contains(active)) return null
    if (active.dataset.writer) return `[data-writer='${active.dataset.writer}']`
    return active.matches("[role='dialog']") ? "[role='dialog']" : null
  }

  focusWriter(selector) {
    const target = this.element.querySelector(selector)
    if (target) target.focus()
  }

  fieldToFocus(focus) {
    return focus ? this.element.querySelector(`#${FOCUS_TARGETS[focus]}`) : null
  }
}
