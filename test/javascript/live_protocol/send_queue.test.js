import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { applyQueued, PermanentError, SendQueue } from "../../../app/javascript/live_protocol/send_queue.js"

const event = (client_id, action_id = client_id) => ({ client_id, action_id })

function memoryStorage(initial = {}) {
  const data = { ...initial }
  return { getItem: (key) => data[key] ?? null, setItem: (key, value) => { data[key] = value }, removeItem: (key) => { delete data[key] }, key: (index) => Object.keys(data)[index] ?? null, get length() { return Object.keys(data).length }, data }
}

function deferred() {
  let resolve
  let reject
  const promise = new Promise((res, rej) => { resolve = res; reject = rej })
  return { promise, resolve, reject }
}

describe("SendQueue", () => {
  let taken
  let shown
  let posted
  let removed
  let statuses
  let storage
  let delays
  let post
  let remove
  let claim
  let claimed
  let claimsDropped

  const build = () => new SendQueue({
    post,
    remove,
    claim,
    storage,
    storageKey: "queue",
    onStatus: (status) => statuses.push(status),
    onClaimDropped: () => { claimsDropped += 1 },
    onTaken: () => { taken += 1 },
    shown: () => shown,
    sleep: (ms) => { delays.push(ms); return Promise.resolve() }
  })

  beforeEach(() => {
    taken = 0
    shown = "the screen"
    posted = []
    removed = []
    statuses = []
    delays = []
    storage = memoryStorage()
    post = vi.fn(async (events) => { posted.push(events) })
    remove = vi.fn(async (id) => { removed.push(id) })
    claimed = []
    claimsDropped = 0
    claim = vi.fn(async () => { claimed.push(posted.length) })
  })

  it("sends events in order", async () => {
    const queue = build()
    queue.enqueue([event("a")])
    queue.enqueue([event("b")])
    await queue.flush()

    expect(posted).toEqual([[event("a")], [event("b")]])
  })

  it("keeps the number of finishes each group was made with, also after a reload", () => {
    post = vi.fn(() => new Promise(() => {}))
    build().enqueue([event("a")], 3)

    expect(build().items).toEqual([{ type: "post", events: [event("a")], finishesCount: 3, unanswered: true }])
  })

  it("names the group that holds a finish, sent or not", () => {
    post = vi.fn(() => new Promise(() => {}))
    const queue = build()
    const before = queue.finish
    queue.enqueue([event("a")], 3)
    queue.enqueueDelete("x")
    const without = queue.finish
    queue.enqueue([event("b"), { ...event("c"), kind: "game_finished" }], 4)

    expect([before, without, queue.finish]).toEqual([undefined, undefined, queue.items[2]])
  })

  it("sends one request at a time", async () => {
    const first = deferred()
    post = vi.fn(() => first.promise)
    const queue = build()
    queue.enqueue([event("a")])
    queue.enqueue([event("b")])
    await Promise.resolve()

    expect(post).toHaveBeenCalledTimes(1)
    first.resolve()
    await queue.flush()
    expect(post).toHaveBeenCalledTimes(2)
  })

  it("keeps order between events and deletions", async () => {
    const order = []
    post = vi.fn(async () => { order.push("post") })
    remove = vi.fn(async () => { order.push("remove") })
    const gate = deferred()
    post.mockImplementationOnce(() => gate.promise.then(() => order.push("post")))
    const queue = build()
    queue.enqueue([event("a", "x")])
    queue.enqueueDelete("x")
    queue.enqueue([event("b")])
    gate.resolve()
    await queue.flush()

    expect(order).toEqual(["post", "remove", "post"])
  })

  it("reports saving, then saved", async () => {
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect([statuses[0], statuses.at(-1)]).toEqual(["saving", "saved"])
  })

  it("does nothing on an empty queue", async () => {
    await build().flush()

    expect(post).not.toHaveBeenCalled()
  })

  it("retries a failed request after 1, 2, 5, 5 seconds", async () => {
    const fails = [new TypeError("x"), new TypeError("x"), new TypeError("x"), new TypeError("x")]
    post = vi.fn(async () => { if (fails.length) throw fails.shift() })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect([delays, post.mock.calls.length]).toEqual([[1000, 2000, 5000, 5000], 5])
  })

  it("keeps the delay at 5 seconds", async () => {
    let fails = 6
    post = vi.fn(async () => { if (fails > 0) { fails -= 1; throw new TypeError("x") } })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect(delays).toEqual([1000, 2000, 5000, 5000, 5000, 5000])
  })

  it("starts the delays over after a success", async () => {
    let fails = 1
    post = vi.fn(async () => { if (fails > 0) { fails -= 1; throw new TypeError("x") } })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()
    fails = 1
    queue.enqueue([event("b")])
    await queue.flush()

    expect(delays).toEqual([1000, 1000])
  })

  it("reports offline during a failure and saved after it", async () => {
    let fails = 1
    post = vi.fn(async () => { if (fails > 0) { fails -= 1; throw new TypeError("x") } })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect(statuses).toEqual(["saving", "offline", "saving", "saved"])
  })

  it("keeps the item through a failure", async () => {
    let fails = 1
    post = vi.fn(async () => { if (fails > 0) { fails -= 1; throw new TypeError("x") } })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect(post.mock.calls.map(([events]) => events)).toEqual([[event("a")], [event("a")]])
  })

  it("stops on a refusal and keeps the item", async () => {
    post = vi.fn(async () => { throw new PermanentError(422) })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect([statuses.at(-1), delays, JSON.parse(storage.data.queue).length]).toEqual(["rejected", [], 1])
  })

  it("tells the refusal with the status", async () => {
    const refusal = new PermanentError(409)
    const told = []
    post = vi.fn(async () => { throw refusal })
    const queue = build()
    queue.onStatus = (...args) => told.push(args)
    queue.enqueue([event("a")])
    await queue.flush()

    expect(told).toEqual([["saving"], ["rejected", refusal]])
  })

  it("tries again on the next enqueue after a refusal", async () => {
    post = vi.fn(async () => { throw new PermanentError(422) })
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()
    post = vi.fn(async () => {})
    queue.post = post
    queue.enqueue([event("b")])
    await queue.flush()

    expect(statuses.at(-1)).toBe("saved")
  })

  it("empties the storage when everything is sent", async () => {
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect(JSON.parse(storage.data.queue)).toEqual([])
  })

  it("keeps an unsent item in the storage while it is being sent", async () => {
    const gate = deferred()
    post = vi.fn(() => gate.promise)
    const queue = build()
    queue.enqueue([event("a")])

    expect(JSON.parse(storage.data.queue)).toEqual([{ type: "post", events: [event("a")] }])
    gate.resolve()
    await queue.flush()
  })

  it("continues the queue after a restart with the same storage", async () => {
    storage = memoryStorage({ queue: JSON.stringify([{ type: "post", events: [event("a")] }, { type: "delete", actionId: "z" }]) })
    const queue = build()
    await queue.flush()

    expect([posted, removed]).toEqual([[[event("a")]], ["z"]])
  })

  it("starts empty on unreadable storage", async () => {
    storage = memoryStorage({ queue: "{not json" })
    const queue = build()

    expect(queue.items).toEqual([])
  })

  it.each(["0", "{}", "null", '"text"'])("starts empty when the storage holds %s", (stored) => {
    storage = memoryStorage({ queue: stored })

    expect(build().items).toEqual([])
  })

  describe("when another tab opens the same storage", () => {
    let first
    let second
    let release

    beforeEach(() => {
      post = vi.fn(() => new Promise((_resolve, reject) => { release = () => reject(new Error("offline")) }))
      first = build()
      first.enqueue([event("a")])
      first.enqueue([event("b")])
      second = build()
    })

    it("gives it the queue with what was not sent", () => {
      expect([first.owned, second.owned, second.items.map((item) => item.events)]).toEqual([false, true, [[event("a")], [event("b")]]])
    })

    it("stores nothing of the first tab any more", () => {
      first.discard()

      expect(JSON.parse(storage.data.queue).map((item) => item.events)).toEqual([[event("a")], [event("b")]])
    })

    it("sends the first action and its deletion when it is undone, as the first tab may have sent it", () => {
      second.enqueueDelete("a")

      expect(second.items.map((item) => item.actionId ?? item.events[0].client_id)).toEqual(["a", "b", "a"])
    })

    it("drops a later action when it is undone: the first tab cannot have sent it yet", () => {
      second.enqueueDelete("b")

      expect(second.items.map((item) => item.events)).toEqual([[event("a")]])
    })

    it("knows whether it has added anything since it loaded the queue", () => {
      const loaded = second.added
      second.enqueueDelete("b")
      const undone = second.added
      first.take()
      const taken = first.added
      first.enqueue([event("c")])

      expect([loaded, undone, taken, first.added]).toEqual([false, true, false, true])
    })

    it("drops the first action when it is undone after a refusal, which means that no attempt saved it", async () => {
      post = vi.fn(() => Promise.reject(new PermanentError(422)))
      const reloaded = build()
      await reloaded.flush()
      post = vi.fn(async () => {})
      reloaded.post = post
      reloaded.enqueueDelete("a")
      await reloaded.flush()

      expect([post.mock.calls, removed, JSON.parse(storage.data.queue)]).toEqual([[[[event("b")]]], [], []])
    })

    describe("and asks what the first tab showed", () => {
      beforeEach(() => {
        vi.spyOn(Date, "now").mockReturnValue(1000)
        second.discard()
      })

      afterEach(() => { vi.restoreAllMocks() })

      it("tells it unless something newer is known", () => {
        expect([999, 1000, 1001].map((since) => first.shownSince(since))).toEqual(["the screen", "the screen", null])
      })

      it("stores it under a name of its own", () => {
        expect(JSON.parse(storage.data.queue_shown)).toEqual({ at: 1000, shown: "the screen" })
      })

      it("knows nothing when nothing was stored", () => {
        storage = memoryStorage()

        expect(build().shownSince(0)).toBeNull()
      })
    })

    it("marks no claim or deletion as unanswered", () => {
      storage.data.queue = JSON.stringify([{ type: "delete", actionId: "z" }, { type: "post", events: [event("a")] }])

      expect(build().items).toEqual([{ type: "delete", actionId: "z" }, { type: "post", events: [event("a")] }])
    })

    it("stops the first tab before its next request and says so", async () => {
      release()
      await first.flush()

      expect([post.mock.calls.length, first.items, taken, statuses]).toEqual([1, [], 1, ["saving", "offline", "saving"]])
    })

    it("gives the queue back with what the second tab added", () => {
      second.enqueue([event("c")])
      first.take()

      expect([first.owned, second.owned, first.items.flatMap((item) => item.events)]).toEqual([true, false, [event("a"), event("b"), event("c")]])
    })

    it("drops a claim left alone when it takes the queue", () => {
      storage.data.queue = JSON.stringify([{ type: "claim" }])
      first.take()

      expect([first.items, claimsDropped]).toEqual([[], 1])
    })

    it("leaves the queue as it is when it has it already", () => {
      const { items } = second
      second.take()

      expect(second.items).toBe(items)
    })
  })

  describe("the actions that never reached the storage", () => {
    let release

    beforeEach(() => {
      storage.setItem = () => { throw new Error("quota") }
      post = vi.fn(() => new Promise((resolve) => { release = resolve }))
    })

    it("names them until a write gets through", () => {
      const queue = build()
      queue.enqueue([event("a1", "a"), event("a2", "a")])
      queue.enqueue([event("b")])
      const before = [...queue.unstored]
      storage.setItem = () => {}
      queue.enqueue([event("c")])

      expect([before, [...queue.unstored]]).toEqual([["a", "b"], []])
    })

    it("leaves out what the server has answered, but not its deletion still waiting", async () => {
      const queue = build()
      queue.enqueue([event("a")])
      queue.enqueue([event("b")])
      queue.enqueueDelete("a")
      remove = vi.fn(() => new Promise(() => {}))
      queue.remove = remove
      release()
      await Promise.resolve()
      await vi.waitFor(() => expect(post).toHaveBeenCalledTimes(2))
      const waiting = [...queue.unstored]
      release()
      await vi.waitFor(() => expect(remove).toHaveBeenCalled())

      expect([waiting, [...queue.unstored]]).toEqual([["a", "b"], ["a"]])
    })

    it("does not count a claim", () => {
      const queue = build()
      queue.enqueueClaim()

      expect(queue.unstored.size).toBe(0)
    })
  })

  describe("the copies of what the tabs show", () => {
    const HOUR = 3600000
    const now = 1000 * HOUR
    const copy = (hours) => JSON.stringify({ at: now - hours * HOUR, shown: "a screen" })
    const unsent = JSON.stringify([{ type: "post", events: [event("a")] }])
    // Refuses what would make the storage longer than its limit, as a browser does.
    const limit = (size) => {
      const { setItem } = storage
      storage.setItem = (key, value) => {
        const rest = Object.entries(storage.data).filter(([name]) => name !== key).flat().join("")
        if (rest.length + key.length + value.length > size) throw new Error("quota")
        setItem(key, value)
      }
    }

    beforeEach(() => {
      vi.spyOn(Date, "now").mockReturnValue(now)
      post = vi.fn(() => new Promise(() => {}))
    })

    afterEach(() => { vi.restoreAllMocks() })

    it("removes its own once nobody needs it", () => {
      const queue = build()
      queue.discard()
      const before = "queue_shown" in storage.data
      shown = null
      queue.discard()

      expect([before, "queue_shown" in storage.data]).toEqual([true, false])
    })

    it("removes the old ones of other games when a page opens, and nothing else", () => {
      storage = memoryStorage({
        live_protocol_queue_12_shown: copy(12), live_protocol_queue_12: "[]", live_protocol_queue_12_tab: "x", live_protocol_queue_2_shown: "{broken",
        live_protocol_queue_3_shown: copy(11), live_protocol_queue_3: "[]", live_protocol_queue_4_shown: copy(99), live_protocol_queue_4: unsent, my_live_protocol_queue_5_shown: copy(99), live_protocol_queue_5_shown_too: copy(99)
      })
      build()

      expect(Object.keys(storage.data).sort()).toEqual([
        "live_protocol_queue_12", "live_protocol_queue_12_tab", "live_protocol_queue_3", "live_protocol_queue_3_shown",
        "live_protocol_queue_4", "live_protocol_queue_4_shown", "live_protocol_queue_5_shown_too", "my_live_protocol_queue_5_shown", "queue_tab"
      ])
    })

    it("gives their place to the queue in a full storage", () => {
      const queue = build()
      storage.data.live_protocol_queue_3_shown = copy(1)
      storage.data.other = "kept"
      limit(JSON.stringify(storage.data).length)
      queue.enqueue([event("a")])

      expect([JSON.parse(storage.data.queue), "live_protocol_queue_3_shown" in storage.data, storage.data.other]).toEqual([[{ type: "post", events: [event("a")] }], false, "kept"])
    })

    it("keeps no outdated copy when the new one does not fit", () => {
      const queue = build()
      queue.enqueue([event("a")])
      limit(JSON.stringify(storage.data).length)
      shown = "a longer screen".repeat(50)
      queue.discard()

      expect([storage.data.queue, queue.shownSince(0)]).toEqual(["[]", null])
    })
  })

  it("has the queue in a full storage that holds the mark of an earlier tab", () => {
    storage = memoryStorage({ queue_tab: "earlier", queue: JSON.stringify([{ type: "post", events: [event("a")] }]) })
    storage.setItem = () => { throw new Error("quota") }

    expect([build().owned, build().items.length]).toEqual([true, 1])
  })

  it("has the queue when the storage is blocked", () => {
    const blocked = () => { throw new Error("blocked") }
    storage = { getItem: blocked, setItem: blocked, removeItem: blocked }

    expect(build().owned).toBe(true)
  })

  it("keeps working when the storage refuses to write", async () => {
    storage.setItem = () => { throw new Error("quota") }
    const queue = build()
    queue.enqueue([event("a")])
    await queue.flush()

    expect(posted).toEqual([[event("a")]])
  })

  it("drops an unsent group with no request", async () => {
    const gate = deferred()
    post = vi.fn(() => gate.promise)
    const queue = build()
    queue.enqueue([event("first")])
    queue.enqueue([event("a", "x"), event("b", "x")])
    queue.enqueueDelete("x")
    gate.resolve()
    await queue.flush()

    expect([post.mock.calls.length, remove.mock.calls.length]).toEqual([1, 0])
  })

  it("drops only that group", async () => {
    const gate = deferred()
    post = vi.fn(() => gate.promise)
    const queue = build()
    queue.enqueue([event("first")])
    queue.enqueue([event("a", "x"), event("b", "y")])
    queue.enqueueDelete("x")

    expect(queue.items[1].events).toEqual([event("b", "y")])
    gate.resolve()
    await queue.flush()
  })

  it("sends a deletion for a group already on its way", async () => {
    const gate = deferred()
    post = vi.fn(() => gate.promise)
    const queue = build()
    queue.enqueue([event("a", "x")])
    queue.enqueueDelete("x")
    gate.resolve()
    await queue.flush()

    expect(removed).toEqual(["x"])
  })

  it("sends a deletion for a group already saved", async () => {
    const queue = build()
    queue.enqueueDelete("x")
    await queue.flush()

    expect(removed).toEqual(["x"])
  })

  it("starts sending a deletion by itself", async () => {
    build().enqueueDelete("x")
    await Promise.resolve()

    expect(remove).toHaveBeenCalledWith("x")
  })

  it("drops a group past a deletion already waiting", async () => {
    const gate = deferred()
    post = vi.fn(() => gate.promise)
    const queue = build()
    queue.enqueue([event("first")])
    queue.enqueueDelete("z")
    queue.enqueue([event("a", "x")])
    queue.enqueueDelete("x")

    expect(queue.items.slice(1)).toEqual([{ type: "delete", actionId: "z" }])
    gate.resolve()
    await queue.flush()
  })

  it("does not take a deletion for the group it names", async () => {
    const gate = deferred()
    post = vi.fn(() => gate.promise)
    const queue = build()
    queue.enqueue([event("first")])
    queue.enqueueDelete("x")
    queue.enqueueDelete("x")

    expect(queue.items.slice(1)).toEqual([{ type: "delete", actionId: "x" }, { type: "delete", actionId: "x" }])
    gate.resolve()
    await queue.flush()
  })

  it("still sends a deletion for a group that failed, since it may have arrived", async () => {
    const pause = deferred()
    let fails = 1
    post = vi.fn(async () => { if (fails > 0) { fails -= 1; throw new TypeError("x") } })
    const queue = new SendQueue({ post, remove, storage, storageKey: "queue", onStatus: () => {}, sleep: () => pause.promise })
    queue.enqueue([event("a", "x")])
    await new Promise((resolve) => { setTimeout(resolve) })
    queue.enqueueDelete("x")
    pause.resolve()
    await queue.flush()

    expect([post.mock.calls.length, remove.mock.calls]).toEqual([2, [["x"]]])
  })

  it("persists the deletion", () => {
    remove = vi.fn(() => new Promise(() => {}))
    build().enqueueDelete("x")

    expect(JSON.parse(storage.data.queue)).toEqual([{ type: "delete", actionId: "x" }])
  })
  describe("claiming the game", () => {
    it("claims before sending what follows", async () => {
      const queue = build()
      queue.enqueueClaim()
      queue.enqueue([event("a")])
      await queue.flush()

      expect([claimed, posted]).toEqual([[0], [[event("a")]]])
    })

    it("keeps the claim in storage until it is answered", () => {
      claim = vi.fn(() => new Promise(() => {}))
      build().enqueueClaim()

      expect(JSON.parse(storage.data.queue)).toEqual([{ type: "claim" }])
    })

    it("sends the claim at once", () => {
      claim = vi.fn(() => new Promise(() => {}))
      build().enqueueClaim()

      expect(claim).toHaveBeenCalledTimes(1)
    })

    it("stops on a refused claim and sends nothing after it", async () => {
      claim = vi.fn(async () => { throw new PermanentError(409) })
      const queue = build()
      queue.enqueueClaim()
      queue.enqueue([event("a")])
      await queue.flush()

      expect([posted, statuses.at(-1)]).toEqual([[], "rejected"])
    })

    describe("with nothing left to write after it", () => {
      const finish = { client_id: "f", action_id: "f", kind: "game_finished" }
      const stored = () => JSON.parse(storage.data.queue)

      it("does not send a claim left alone in storage by an earlier visit", async () => {
        storage = memoryStorage({ queue: JSON.stringify([{ type: "claim" }]) })
        const queue = build()
        await queue.flush()

        expect([queue.items, claim.mock.calls.length, statuses]).toEqual([[], 0, ["saved"]])
      })

      it("drops the claim with the undone action behind it, and tells so", async () => {
        claim = vi.fn(async () => { throw new PermanentError(422) })
        const queue = build()
        queue.enqueueClaim()
        queue.enqueue([event("a", "x")])
        await queue.flush()
        queue.enqueueDelete("x")
        await queue.flush()

        expect([stored(), claim.mock.calls.length, claimsDropped, statuses.at(-1)]).toEqual([[], 1, 1, "saved"])
      })

      it("does not repeat a claim that failed on its way", async () => {
        claim.mockRejectedValueOnce(new TypeError("x"))
        const queue = build()
        const pause = deferred()
        queue.sleep = () => pause.promise
        queue.enqueueClaim()
        queue.enqueue([event("a", "x")])
        await new Promise((resolve) => { setTimeout(resolve) })
        queue.enqueueDelete("x")
        pause.resolve()
        await queue.flush()

        expect([stored(), claim.mock.calls.length, statuses.at(-1)]).toEqual([[], 1, "saved"])
      })

      it("drops the claim with the finish behind it, and tells so", () => {
        storage = memoryStorage({ queue: JSON.stringify([{ type: "claim" }, { type: "post", events: [finish] }]) })
        const queue = build()
        queue.dropFinish()

        expect([queue.items, stored(), claimsDropped]).toEqual([[], [], 1])
      })

      it("keeps the claim while another action waits behind it", () => {
        claim = vi.fn(() => new Promise(() => {}))
        const queue = build()
        queue.enqueueClaim()
        queue.enqueue([event("a", "x")])
        queue.enqueue([event("b", "y")])
        queue.enqueueDelete("x")

        expect([stored(), claimsDropped]).toEqual([[{ type: "claim" }, { type: "post", events: [event("b", "y")] }], 0])
      })
    })
  })

  describe("dropping the finish of the game", () => {
    const finish = { client_id: "f", action_id: "f", kind: "game_finished" }
    const stored = () => JSON.parse(storage.data.queue)

    it("keeps everything else, in order, also in storage", () => {
      storage = memoryStorage({
        queue: JSON.stringify([
          { type: "claim" }, { type: "post", events: [event("a"), finish] }, { type: "delete", actionId: "x" },
          { type: "post", events: [finish] }, { type: "post", events: [event("b")] }
        ])
      })
      const queue = build()
      queue.dropFinish()

      const kept = [{ type: "claim" }, { type: "post", events: [event("a")] }, { type: "delete", actionId: "x" }, { type: "post", events: [event("b")] }]
      expect([queue.items, stored()]).toEqual([kept, kept])
    })

    it("does not send the action on its way twice", async () => {
      const first = deferred()
      post = vi.fn(() => first.promise)
      const queue = build()
      queue.enqueue([event("a")])
      queue.enqueue([finish])
      queue.dropFinish()
      first.resolve()
      await queue.flush()

      expect([post.mock.calls, stored(), statuses.at(-1)]).toEqual([[[[event("a")]]], [], "saved"])
    })

    it("does not repeat a finish that failed on its way", async () => {
      post.mockRejectedValueOnce(new TypeError("x"))
      const queue = build()
      const pause = deferred()
      queue.sleep = () => pause.promise
      queue.enqueue([finish])
      await new Promise((resolve) => { setTimeout(resolve) })
      queue.dropFinish()
      pause.resolve()
      await queue.flush()

      expect([post.mock.calls.length, stored(), statuses.at(-1)]).toEqual([1, [], "saved"])
    })
  })

  describe("undoing the finish of the game on its way", () => {
    const finish = { client_id: "f", action_id: "f", kind: "game_finished" }
    const deletion = { type: "delete", actionId: "f", finish: true }
    const stored = () => JSON.parse(storage.data.queue)
    const settle = () => new Promise((resolve) => { setTimeout(resolve) })
    let first
    let pause
    let queue

    beforeEach(() => {
      first = deferred()
      pause = deferred()
      post.mockImplementationOnce(() => first.promise)
      queue = build()
      queue.sleep = () => pause.promise
      queue.enqueue([finish])
    })

    it("does not repeat one that failed, and sends its deletion before what follows", async () => {
      first.reject(new TypeError("x"))
      await settle()
      queue.enqueueDelete("f")
      queue.enqueue([event("b")])
      const waiting = stored()
      pause.resolve()
      await queue.flush()

      expect([waiting, post.mock.calls, removed, stored()])
        .toEqual([[deletion, { type: "post", events: [event("b")] }], [[[finish]], [[event("b")]]], ["f"], []])
    })

    it("does not repeat one that fails after the undo", async () => {
      queue.enqueueDelete("f")
      first.reject(new TypeError("x"))
      pause.resolve()
      await queue.flush()

      expect([post.mock.calls.length, removed, statuses.at(-1)]).toEqual([1, ["f"], "saved"])
    })

    it("sends the deletion once the finish is answered", async () => {
      queue.enqueueDelete("f")
      await settle()
      const before = [...removed]
      first.resolve()
      await queue.flush()

      expect([before, removed, post.mock.calls.length]).toEqual([[], ["f"], 1])
    })

    it("sends only the deletion after a reload", async () => {
      queue.enqueueDelete("f")
      const reloaded = build()
      await reloaded.flush()

      expect([post.mock.calls.length, removed]).toEqual([1, ["f"]])
    })

    it("forgets the deletion too once the game is finished, and keeps any other", () => {
      queue.enqueueDelete("f")
      queue.enqueueDelete("x")
      queue.dropFinish()

      expect(stored()).toEqual([{ type: "delete", actionId: "x" }])
    })

    it("keeps the finish when another action is undone", () => {
      queue.enqueueDelete("x")

      expect(stored()).toEqual([{ type: "post", events: [finish] }, { type: "delete", actionId: "x" }])
    })

    it("needs no deletion for one that never went", async () => {
      queue.enqueueDelete("f")
      queue.enqueue([{ ...finish, client_id: "g", action_id: "g" }])
      queue.enqueueDelete("g")

      expect(stored()).toEqual([deletion])
    })
  })

  describe("undoing the finish of the game once it was refused", () => {
    const finish = { client_id: "f", action_id: "f", kind: "game_finished" }
    const lost = () => Promise.reject(new TypeError("x"))
    const refused = () => Promise.reject(new PermanentError(401))
    const stored = () => JSON.parse(storage.data.queue)
    let queue

    const send = async (...answers) => {
      answers.forEach((answer) => post.mockImplementationOnce(answer))
      queue = build()
      queue.enqueue([finish])
      await queue.flush()
    }

    it("sends its deletion when an earlier answer was lost", async () => {
      await send(lost, refused)
      queue.enqueueDelete("f")
      const waiting = stored()
      await queue.flush()

      expect([waiting, post.mock.calls.length, removed, stored()]).toEqual([[{ type: "delete", actionId: "f", finish: true }], 2, ["f"], []])
    })

    it("sends its deletion when it is refused again after a reload", async () => {
      await send(lost, refused)
      post.mockImplementationOnce(refused)
      const reloaded = build()
      await reloaded.flush()
      reloaded.enqueueDelete("f")
      await reloaded.flush()

      expect([post.mock.calls.length, removed]).toEqual([3, ["f"]])
    })

    it("sends nothing when no answer was lost", async () => {
      await send(refused)
      queue.enqueueDelete("f")
      await queue.flush()

      expect([post.mock.calls.length, removed, stored(), statuses.at(-1)]).toEqual([1, [], [], "saved"])
    })

    it("sends its deletion when the finish was not alone in its group", async () => {
      post.mockImplementationOnce(lost).mockImplementationOnce(refused)
      queue = build()
      queue.enqueue([event("e", "f"), finish])
      await queue.flush()
      queue.enqueueDelete("f")
      await queue.flush()

      expect([post.mock.calls.at(-1), removed, stored()]).toEqual([[[event("e", "f")]], ["f"], []])
    })

    it("sends nothing for an action that is not a finish", async () => {
      post.mockImplementationOnce(lost).mockImplementationOnce(refused)
      queue = build()
      queue.enqueue([event("a")])
      await queue.flush()
      queue.enqueueDelete("a")
      await queue.flush()

      expect([post.mock.calls.length, removed, stored()]).toEqual([2, [], []])
    })
  })

  describe("discarding", () => {
    it("drops every unsent item and forgets them in storage", () => {
      post = vi.fn(() => new Promise(() => {}))
      const queue = build()
      queue.enqueue([event("a")])
      queue.enqueueDelete("x")
      queue.discard()

      expect([queue.items, JSON.parse(storage.data.queue)]).toEqual([[], []])
    })

    it("sends nothing more after the request on its way", async () => {
      const first = deferred()
      post = vi.fn(() => first.promise)
      const queue = build()
      queue.enqueue([event("a")])
      queue.enqueue([event("b")])
      const flushed = queue.flush()
      queue.discard()
      first.resolve()
      await flushed

      expect([post.mock.calls.length, statuses.at(-1)]).toEqual([1, "saved"])
    })
  })

  it("carries the body of a refusal", () => {
    expect(new PermanentError(409, { writer: { kind: "web" } }).body).toEqual({ writer: { kind: "web" } })
  })

  it("has no body for a bare refusal", () => {
    expect(new PermanentError(422).body).toBeNull()
  })
})

describe("applyQueued", () => {
  it("adds unsent events after the server's", () => {
    expect(applyQueued([event("a")], [{ type: "post", events: [event("b")] }]).events).toEqual([event("a"), event("b")])
  })

  it("does not double an event the server already has", () => {
    expect(applyQueued([event("a")], [{ type: "post", events: [event("a")] }]).events).toEqual([event("a")])
  })

  it("applies unsent deletions and names what they removed", () => {
    const server = [event("a", "x"), event("b", "y")]

    expect(applyQueued(server, [{ type: "delete", actionId: "y" }])).toEqual({ events: [event("a", "x")], removed: [event("b", "y")] })
  })

  it("skips a claim", () => {
    expect(applyQueued([event("a", "x"), { client_id: "b" }], [{ type: "claim" }])).toEqual({ events: [event("a", "x"), { client_id: "b" }], removed: [] })
  })

  it("applies them in queue order", () => {
    const items = [{ type: "post", events: [event("b", "y")] }, { type: "delete", actionId: "y" }]

    expect(applyQueued([], items)).toEqual({ events: [], removed: [event("b", "y")] })
  })
})
