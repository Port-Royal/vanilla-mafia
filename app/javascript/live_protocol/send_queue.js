// Keeps the judge's actions on their way to the server, strictly in order and one request at a
// time. An item stays in storage until the server has answered, so a lost connection or a reload
// loses nothing. Sending again is safe: the server recognises events by client_id. A claim of the
// game, when the page needs one before writing, goes through the queue too, ahead of the writes.
// All tabs of a browser share the storage, so one tab has the queue at a time: the last to open the game or to take the
// queue. It marks the storage with its own id. Another tab neither sends nor stores anything from then on. Beside the
// queue lies what its tab shows (`shown`), for the tab that takes the queue with no connection or opens on an older
// journal. That copy is large, tens of KB for a game, so it goes once the game is saved, and copies left by other games
// go in time.

const RETRY_DELAYS = [1000, 2000, 5000]
const COPY = /^live_protocol_queue_.+_shown$/
// Longer than any game. A tab that still records stores its copy again with the next action.
const COPY_KEPT = 12 * 60 * 60 * 1000

export class PermanentError extends Error {
  constructor(status, body = null) {
    super(`The server refused the request: ${status}`)
    this.status = status
    this.body = body
  }
}

const isFinish = (event) => event.kind === "game_finished"
const actionIds = (item) => (item.events ? item.events.map((event) => event.action_id) : [item.actionId])

const wait = (ms) => new Promise((resolve) => { setTimeout(resolve, ms) })

export class SendQueue {
  constructor({ post, remove, claim, storage, storageKey, onStatus, onClaimDropped, onTaken = () => {}, shown = () => null, sleep = wait, ready = () => null }) {
    Object.assign(this, { post, remove, claim, storage, storageKey, onStatus, onClaimDropped, onTaken, shown, sleep, ready })
    this.tabKey = `${storageKey}_tab`
    this.shownKey = `${storageKey}_shown`
    this.tab = crypto.randomUUID()
    this.removeOldCopies()
    this.claimStorage()
    this.current = null
    this.draining = null
    this.failures = 0
  }

  // With no mark to read, as in a blocked storage, every tab keeps a queue of its own.
  get owned() {
    try {
      return [this.tab, null].includes(this.storage.getItem(this.tabKey))
    } catch {
      return true
    }
  }

  // Takes the queue from another tab, with what that tab has not sent.
  take() {
    if (!this.owned) this.claimStorage()
  }

  // The old mark goes first: a full storage refuses a new one, and this tab must not be left without the queue.
  claimStorage() {
    this.attempt(() => this.storage.removeItem(this.tabKey))
    this.write(this.tabKey, this.tab)
    this.items = this.load()
    // Whether the page has added to what it loaded.
    this.added = false
    // The actions recorded or undone since the storage last took the queue: another tab that takes it knows nothing of them.
    this.unstored = new Set()
    this.dropLoneClaim()
  }

  // `finishesCount`: how many finishes of the game the page knew of when the judge made the events.
  enqueue(events, finishesCount) {
    this.items.push({ type: "post", events, finishesCount })
    this.added = true
    events.forEach((event) => this.unstored.add(event.action_id))
    this.persist()
    this.flush()
  }

  // A finish that may have arrived is not repeated once undone: arriving again, it would end the game for good. Its
  // deletion still goes: the server refuses it if the finish got through, and so the page learns that the game is finished.
  enqueueDelete(actionId) {
    this.added = true
    this.unstored.add(actionId)
    if (this.finishMayHaveArrived(actionId)) {
      this.dropFinish()
      this.items.push({ type: "delete", actionId, finish: true })
    } else if (!this.dropUnsent(actionId)) this.items.push({ type: "delete", actionId })
    this.persist()
    this.flush()
  }

  enqueueClaim() {
    this.items.push({ type: "claim" })
    this.persist()
    this.flush()
  }

  // Another writer took the game, or the judge deletes what a finished game refused: nothing unsent goes out any more.
  discard() {
    this.items = []
    this.persist()
  }

  // Whether a finish waits that is not on its way: never sent, or refused. One on its way may be the very finish heard of.
  get finishWaiting() {
    return this.items.some((item) => item !== this.current && item.type === "post" && item.events.some(isFinish))
  }

  // On its way, or refused after an attempt that got no answer: that attempt may have saved it.
  finishMayHaveArrived(actionId) {
    return this.items.some((item) => (item === this.current || item.unanswered) && item.events?.some((event) => isFinish(event) && event.action_id === actionId))
  }

  // The game is finished already, so its finish has nothing left to do: sent after the result is reset, it would
  // finish the game again. Nor has the deletion of one: the server refuses it until a reset, and then the old finish
  // does not count anyway. The rest stays, the very same items: one on its way is known by its identity.
  dropFinish() {
    this.items = this.items
      .map((item) => (item.type === "post" && item.events.some(isFinish) ? { ...item, events: item.events.filter((event) => !isFinish(event)) } : item))
      .filter((item) => !item.finish && (item.type !== "post" || item.events.length > 0))
    this.dropLoneClaim()
    this.persist()
  }

  // The group that holds an unsent finish, on its way or not.
  get finish() {
    return this.items.find((item) => item.type === "post" && item.events.some(isFinish))
  }

  flush() {
    this.draining ??= this.drain().finally(() => { this.draining = null })
    return this.draining
  }

  // Not yet sent means nothing to tell the server. A group on its way is another matter: it may
  // already have arrived, so it gets a deletion of its own. So may the first one loaded: it goes
  // again before its deletion, so that the server knows its first request too, should that come later.
  dropUnsent(actionId) {
    const inQueue = (item) => item !== this.current && !item.unanswered && item.type === "post" && item.events.some((event) => event.action_id === actionId)
    if (!this.items.some(inQueue)) return false

    this.items = this.items
      .map((item) => (inQueue(item) ? { ...item, events: item.events.filter((event) => event.action_id !== actionId) } : item))
      .filter((item) => item.type !== "post" || item.events.length > 0)
    this.dropLoneClaim()
    return true
  }

  // A claim is only for the writes after it: left alone it could be refused on every reload. One on its way goes too,
  // and is not repeated. The page is told, since its next write needs a claim again.
  dropLoneClaim() {
    if (this.items.at(-1)?.type !== "claim") return
    this.items.pop()
    this.onClaimDropped()
  }

  async drain() {
    while (this.items.length > 0) {
      this.onStatus("saving")
      // The page may have to read the journal first. An item waiting for that is not on its way: it may be dropped.
      const waiting = this.ready()
      if (waiting) await waiting
      if (!this.owned) {
        this.items = []
        this.onTaken()
        return
      }
      if (this.items.length === 0) break
      const stop = await this.sendFirst()
      if (stop) return
    }
    this.onStatus("saved")
  }

  async sendFirst() {
    [this.current] = this.items
    try {
      await this.deliver(this.current)
      this.items = this.items.filter((item) => item !== this.current)
      this.settleAnswered()
      this.failures = 0
      this.persist()
      return false
    } catch (error) {
      if (error instanceof PermanentError) {
        this.settleRefused()
        this.onStatus("rejected", error)
        return true
      }
      if (this.current.events?.some(isFinish)) {
        this.current.unanswered = true
        this.persist()
      }
      this.onStatus("offline")
      await this.sleep(RETRY_DELAYS[Math.min(this.failures, RETRY_DELAYS.length - 1)])
      this.failures += 1
      return false
    } finally {
      this.current = null
    }
  }

  // What the server has answered is not lost, stored or not. A deletion of the same action may still wait.
  settleAnswered() {
    const waiting = new Set(this.items.flatMap(actionIds))
    actionIds(this.current).filter((id) => !waiting.has(id)).forEach((id) => this.unstored.delete(id))
  }

  // The server takes again what it has saved, so an action it refuses never was. Only a finish may have been saved and
  // then gone with the result.
  settleRefused() {
    if (!this.current.events?.some(isFinish)) delete this.current.unanswered
  }

  deliver(item) {
    if (item.type === "claim") return this.claim()
    return item.type === "post" ? this.post(item.events) : this.remove(item.actionId)
  }

  // The page that stored the queue may have sent its first item, and no other, with no answer so far.
  load() {
    const stored = this.read(this.storageKey)
    return Array.isArray(stored) ? stored.map((item, index) => (index === 0 && item.type === "post" ? { ...item, unanswered: true } : item)) : []
  }

  // What the tab that had the queue showed when it last stored it, if that was no earlier than `since`.
  shownSince(since) {
    const stored = this.read(this.shownKey)
    return stored?.at >= since ? stored.shown : null
  }

  read(key) {
    try {
      return JSON.parse(this.storage.getItem(key))
    } catch {
      return null
    }
  }

  persist() {
    if (!this.owned) return
    const stored = this.write(this.storageKey, JSON.stringify(this.items))
    if (stored) this.unstored.clear()
    this.copyShown(stored)
  }

  // The old copy goes first: one that the new one does not replace, in a full storage, would be outdated. So would one
  // with actions that the stored queue lacks: another tab would show them as recorded.
  copyShown(stored) {
    const shown = stored && this.shown()
    this.attempt(() => this.storage.removeItem(this.shownKey))
    if (shown) this.attempt(() => this.storage.setItem(this.shownKey, JSON.stringify({ at: Date.now(), shown })))
  }

  // The unsent actions matter more than any copy. Says whether the storage took the value.
  write(key, value) {
    if (this.attempt(() => this.storage.setItem(key, value))) return true
    this.removeCopies(() => true)
    return this.attempt(() => this.storage.setItem(key, value))
  }

  // Of games nobody records any more: nothing of theirs is unsent.
  removeOldCopies() {
    const kept = Date.now() - COPY_KEPT
    this.removeCopies((key) => !(this.read(key)?.at > kept) && !this.read(key.replace(/_shown$/, ""))?.length)
  }

  removeCopies(chosen) {
    this.attempt(() => {
      const keys = Array.from({ length: this.storage.length }, (_, index) => this.storage.key(index))
      keys.filter((key) => COPY.test(key) && chosen(key)).forEach((key) => this.storage.removeItem(key))
    })
  }

  // Storage can be full or blocked. The queue still works until the page closes.
  attempt(change) {
    try {
      change()
      return true
    } catch {
      return false
    }
  }
}

// What the journal looks like once everything still in the queue has reached the server.
export function applyQueued(serverEvents, items) {
  let events = serverEvents
  const removed = []
  items.forEach((item) => {
    if (item.type === "post") {
      const known = new Set(events.map((event) => event.client_id))
      events = [...events, ...item.events.filter((event) => !known.has(event.client_id))]
    } else if (item.type === "delete") {
      removed.push(...events.filter((event) => event.action_id === item.actionId))
      events = events.filter((event) => event.action_id !== item.actionId)
    }
  })
  return { events, removed }
}
