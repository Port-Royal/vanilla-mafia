import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"
import LiveProtocolController from "../../../app/javascript/controllers/live_protocol_controller.js"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"

const cable = vi.hoisted(() => ({ callbacks: null }))

vi.mock("@rails/actioncable", () => ({
  createConsumer: () => ({
    subscriptions: {
      create: (_params, callbacks) => {
        cable.callbacks = callbacks
        return { unsubscribe() {} }
      }
    }
  })
}))

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))
const TEXT_GROUPS = ["review", "filter", "summary", "sheet", "writer", "connection", "common", "strip", "roles", "deal", "speech", "vote", "night", "best", "leaving", "finish", "results", "out", "actions", "pending", "log", "errors"]
const texts = Object.fromEntries(TEXT_GROUPS.map((group) => [group, new Proxy({}, { get: (_target, name) => `${group}.${String(name)}` })]))
const actions = [{ type: "finish_deal", mode: "static", seats: [5], text: "план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
const events = actions.reduce((done, action, index) =>
  [...done, ...decide(replay(players, done), action).events.map((event, part) => ({ ...event, client_id: `${index}-${part}`, action_id: `a${index}` }))], [])
const me = { kind: "web", user: "Анна", claimed_at: "2026-12-02T14:00:00.000Z", web_id: "my-browser", user_id: 7 }
const mafhost = { kind: "api_token", device: "Pixel", user: "Mr. Wolf", claimed_at: "2026-12-02T15:00:00.000Z" }
const OUTDATED = "errors.finish_outdated"
const READ_AGAIN_DELAY = 2000

class TestController extends LiveProtocolController {
  get textsValue() { return texts }
}

const json = (status, body) => Promise.resolve(new Response(body === undefined ? "" : JSON.stringify(body), { status }))
const settle = async () => {
  for (let step = 0; step < 10; step += 1) await Promise.resolve()
  await new Promise((resolve) => { setTimeout(resolve, 0) })
}

describe("LiveProtocolController and a finish made before the game was finished and reset elsewhere", () => {
  let application
  let controller
  let calls
  let game
  let online
  let resume

  const press = (code, options = {}) => document.dispatchEvent(new KeyboardEvent("keydown", { code, bubbles: true, cancelable: true, ...options }))
  const finish = async () => {
    press("KeyD", { shiftKey: true })
    await settle()
  }
  const suspect = async (seat) => {
    press("KeyS")
    press(`Digit${seat}`)
    press("Enter")
    await settle()
  }
  const queued = () => JSON.parse(window.localStorage.getItem("live_protocol_queue_1") ?? "[]")
  const queuedKinds = () => queued().flatMap((item) => item.events.map((event) => event.kind))
  const hint = () => document.querySelector(".lp-flash")?.textContent
  const status = () => document.querySelector(".lp-status").textContent
  const writes = () => calls.filter((call) => call.url === "/events" && call.method === "POST")
  const screen = () => [controller.state.stage, hint(), status(), window.location.hash]

  const finishElsewhere = () => Object.assign(game, { finished: true, finishes_count: game.finishes_count + 1 })
  const reset = () => { game.finished = false }

  // The journal as the server sends it: a finish whose result was reset is left out, and the next write deletes it.
  const readable = () => (game.finished ? game.events : game.events.filter((event) => event.kind !== "game_finished"))

  // The server as far as the finishes go.
  const write = (body) => {
    const fresh = body.events.filter((event) => !game.events.some((saved) => saved.client_id === event.client_id))
    const last = fresh.find((event) => event.kind === "game_finished")
    if (fresh.length === 0) return json(200, { saved: [] })
    if (game.finished || (last && body.finishes_count !== undefined && body.finishes_count !== game.finishes_count)) return json(409)
    game.events = [...readable(), ...fresh]
    if (last) finishElsewhere()
    return json(200, { saved: [] })
  }
  const journal = () => ({ players, events: readable(), writer: game.finished ? null : game.writer, finished: game.finished, finishes_count: game.finishes_count })
  const serve = (url, options) => {
    if (url === "/journal") return json(200, journal())
    return options.method === "DELETE" ? json(200, {}) : write(JSON.parse(options.body))
  }

  const mount = async () => {
    document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
      data-live-protocol-players-value='${JSON.stringify(players)}'
      data-live-protocol-events-value='${JSON.stringify(readable())}'
      data-live-protocol-game-id-value="1"
      data-live-protocol-user-id-value="7"
      data-live-protocol-events-url-value="/events"
      data-live-protocol-journal-url-value="/journal"
      data-live-protocol-writer-url-value="/writer"
      data-live-protocol-after-finish-url-value="#form"
      data-live-protocol-finished-value="${game.finished}"
      data-live-protocol-finishes-count-value="${game.finishes_count}"
      data-live-protocol-writer-value='${JSON.stringify(game.writer)}'></div>`
    application = Application.start()
    application.register("live-protocol", TestController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("lp"), "live-protocol")
    controller.queue.sleep = () => new Promise((resolve) => { resume = resolve })
    await settle()
  }
  const reload = async () => {
    teardown(application)
    online = true
    await mount()
  }
  const retry = async () => {
    online = true
    resume()
    await settle()
  }
  const resubscribe = async () => {
    cable.callbacks.connected()
    await settle()
  }

  beforeEach(async () => {
    window.location.hash = ""
    window.localStorage.clear()
    window.localStorage.setItem("live_protocol_writer_1", "my-browser")
    calls = []
    online = true
    game = { events, writer: me, finished: false, finishes_count: 2 }
    vi.stubGlobal("fetch", vi.fn((url, options = {}) => {
      calls.push({ url, method: options.method ?? "GET", body: options.body ? JSON.parse(options.body) : null })
      return online ? serve(url, options) : Promise.reject(new TypeError("offline"))
    }))
    await mount()
  })

  afterEach(() => {
    controller.queue.discard()
    teardown(application)
    vi.unstubAllGlobals()
    window.location.hash = ""
  })

  it("names the finishes the page knows of and opens the form once the finish is saved", async () => {
    await finish()

    expect([writes().map((call) => call.body.finishes_count), game.finished, window.location.hash]).toEqual([[2], true, "#form"])
  })

  it("says nothing on a page opened with no unsent finish", () => {
    expect(hint()).toBeUndefined()
  })

  it("says nothing when the finished game refused another action and its result is reset", async () => {
    finishElsewhere()
    await suspect(2)
    const refused = [queuedKinds(), status()]
    reset()
    await resubscribe()

    expect([refused, queued(), screen()]).toEqual([[["suspect"], "connection.rejected_finished"], [], ["speech", undefined, "connection.saved", ""]])
  })

  it("says nothing when the result is reset before the page that was refused another action reads of the finish", async () => {
    vi.mocked(fetch).mockImplementationOnce(() => json(409))
    await suspect(2)

    expect([queued(), screen()]).toEqual([[], ["speech", undefined, "connection.saved", ""]])
  })

  describe("with the connection lost", () => {
    beforeEach(async () => {
      online = false
      await suspect(2)
      await finish()
      finishElsewhere()
      reset()
    })

    it.each([
      ["the finish is sent again", retry],
      ["the page is loaded again", reload],
      ["the journal is read before the finish is sent", async () => { online = true; await resubscribe(); await retry() }]
    ])("drops the finish, says so and sends the rest when %s", async (_name, reconnect) => {
      await reconnect()

      expect([game.finished, game.events.at(-1).kind, queued(), screen()]).toEqual([false, "suspect", [], ["speech", OUTDATED, "connection.saved", ""]])
    })

    it("sends no finish it knows to be outdated", async () => {
      await reload()

      expect(writes().slice(1).flatMap((call) => call.body.events.map((event) => event.kind))).toEqual(["suspect"])
    })

    it("finishes the game when the judge does it again", async () => {
      await retry()
      await finish()

      expect([writes().at(-1).body.finishes_count, game.finished, window.location.hash]).toEqual([3, true, "#form"])
    })

    it("takes the hint off with the next action", async () => {
      await retry()
      await suspect(3)

      expect(hint()).toBeUndefined()
    })

    it("says nothing about a finish the judge has undone", async () => {
      press("KeyZ", { ctrlKey: true })
      await retry()

      expect([game.finished, queued(), screen()]).toEqual([false, [], ["speech", undefined, "connection.saved", ""]])
    })

    it("only tells of the loss when another writer leads by then", async () => {
      game.writer = mafhost
      online = true
      await resubscribe()

      expect([document.querySelector(".lp-writer--lost") !== null, hint(), queued()]).toEqual([true, undefined, []])
    })

    it("still sends a finish stored without the number", async () => {
      window.localStorage.setItem("live_protocol_queue_1", JSON.stringify(queued().map(({ type, events: list }) => ({ type, events: list }))))
      controller.queue.persist = () => {}
      await reload()

      expect([game.finished, writes().at(-1).body.finishes_count, queued()]).toEqual([true, undefined, []])
    })
  })

  it("says nothing when the page saw the game finished before the reset", async () => {
    online = false
    await finish()
    online = true
    finishElsewhere()
    await resubscribe()
    const ended = [document.querySelector(".lp-writer").textContent.trim(), queued()]
    reset()
    await resubscribe()

    expect([ended, game.finished, hint()]).toEqual([["writer.take_over_finished", []], false, undefined])
  })

  it("lets the judge finish a game whose finish and reset the page has read of", async () => {
    finishElsewhere()
    reset()
    await resubscribe()
    await finish()

    expect([writes().map((call) => call.body.finishes_count), game.finished, window.location.hash]).toEqual([[3], true, "#form"])
  })

  it("keeps an unsent finish when the journal tells of no other", async () => {
    online = false
    await finish()
    online = true
    await resubscribe()

    expect([queuedKinds(), controller.state.stage, hint()]).toEqual([["game_finished"], "finished", undefined])
  })

  it("keeps an unsent finish when the server does not count the finishes", async () => {
    online = false
    await finish()
    online = true
    delete game.finishes_count
    await resubscribe()

    expect([queuedKinds(), controller.finishesCount]).toEqual([["game_finished"], 2])
  })

  describe("with a finish made after a finish and a reset elsewhere the page has read of, and not sent yet", () => {
    const hear = async (news) => {
      cable.callbacks.received({ scope: "journal", finished: true, ...news })
      await settle()
    }

    beforeEach(async () => {
      finishElsewhere()
      reset()
      await resubscribe()
      online = false
      await suspect(2)
      await finish()
    })

    it("keeps the finish when the news of the old one comes late, and finishes the game with it", async () => {
      await hear({ finishes_count: 3 })
      const kept = [queuedKinds(), controller.state.stage]
      await retry()

      expect([kept, game.finished, window.location.hash]).toEqual([[["suspect", "game_finished"], "finished"], true, "#form"])
    })

    it.each([
      ["of a newer finish", { finishes_count: 4 }],
      ["that does not say which finish it is about", {}]
    ])("drops the finish at news %s", async (_name, news) => {
      await hear(news)

      expect(queuedKinds()).toEqual(["suspect"])
    })

    it("drops a finish stored without the number", async () => {
      delete controller.queue.finish.finishesCount
      await hear({ finishes_count: 3 })

      expect(queuedKinds()).toEqual(["suspect"])
    })

    // A game finished before the finishes were counted: its number does not tell that the finish is another one.
    it("drops the finish when the game is finished with no newer number, once the journal says so", async () => {
      game.finished = true
      online = true
      await hear({ finishes_count: 3 })

      expect([queuedKinds(), document.querySelector(".lp-writer").textContent.trim()]).toEqual([["suspect"], "writer.take_over_finished"])
    })
  })

  describe("with its finish saved and only the answer lost", () => {
    beforeEach(async () => {
      vi.mocked(fetch).mockImplementationOnce((url, options) => serve(url, options).then(() => { throw new TypeError("offline") }))
      await finish()
    })

    it("opens the form once the finish is answered, with the journal read in between", async () => {
      await resubscribe()
      const before = [queuedKinds(), controller.state.stage]
      await retry()

      expect([before, game.finished, window.location.hash]).toEqual([[["game_finished"], "finished"], true, "#form"])
    })

    it("does not open the form once the result is reset", async () => {
      reset()
      await resubscribe()
      await retry()

      expect([game.finished, queued(), window.location.hash]).toEqual([false, [], ""])
    })

    it.each([
      ["the journal is read", resubscribe],
      ["the page is loaded again", reload]
    ])("shows the game going on after a reset and tells the judge to finish it again, once %s", async (_name, read) => {
      reset()
      await read()

      expect([controller.state.stage, hint()]).toEqual(["speech", OUTDATED])
    })
  })

  describe("when the journal cannot be read", () => {
    const pass = (ms) => vi.advanceTimersByTimeAsync(ms)
    const signal = (finished) => cable.callbacks.received({ scope: "journal", finished })
    const reads = () => calls.filter((call) => call.url === "/journal").length
    const noAnswer = () => Promise.reject(new TypeError("offline"))
    let answer

    beforeEach(async () => {
      await resubscribe()
      vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] })
      answer = noAnswer
      vi.mocked(fetch).mockImplementation((url, options = {}) => {
        calls.push({ url, method: options.method ?? "GET", body: options.body ? JSON.parse(options.body) : null })
        return url === "/journal" && answer ? answer() : serve(url, options)
      })
      calls = []
    })

    afterEach(() => { vi.useRealTimers() })

    it.each([["gets no answer", noAnswer], ["fails on the server", () => json(500)]])(
      "reads it again after its outdated finish was refused and the read %s", async (_name, failure) => {
        answer = failure
        finishElsewhere()
        reset()
        press("KeyD", { shiftKey: true })
        await pass(READ_AGAIN_DELAY - 1)
        const before = [reads(), controller.state.stage]
        answer = null
        await pass(1)

        expect([before, reads(), game.finished, screen()]).toEqual([[1, "finished"], 2, false, ["speech", OUTDATED, "connection.saved", ""]])
      }
    )

    it("finishes the game after a finish and a reset it heard of while the reads failed", async () => {
      finishElsewhere()
      signal(true)
      await pass(0)
      reset()
      signal(false)
      answer = null
      await pass(READ_AGAIN_DELAY)
      press("KeyD", { shiftKey: true })
      await pass(0)

      expect([writes().map((call) => call.body.finishes_count), game.finished, window.location.hash]).toEqual([[3], true, "#form"])
    })

    // The page has read of the finish elsewhere and the reset already when the news of that finish comes, with no number.
    it("says nothing of its dropped finish when the judge has finished the game again before the read", async () => {
      finishElsewhere()
      reset()
      answer = null
      cable.callbacks.connected()
      await pass(0)
      answer = noAnswer
      cable.callbacks.connected()
      press("KeyD", { shiftKey: true })
      await pass(0)
      signal(true)
      const dropped = [queued(), controller.finishDropped]
      press("KeyZ", { ctrlKey: true })
      press("KeyD", { shiftKey: true })
      answer = null
      cable.callbacks.connected()
      await pass(0)
      const waiting = [controller.state.stage, hint()]
      await pass(READ_AGAIN_DELAY)

      expect([dropped, waiting, game.finished, window.location.hash]).toEqual([[[], true], ["finished", undefined], true, "#form"])
    })

    it("repeats the read until it is answered", async () => {
      signal(true)
      await pass(2 * READ_AGAIN_DELAY)
      answer = null
      await pass(5 * READ_AGAIN_DELAY)

      expect(reads()).toBe(4)
    })

    it("does not repeat a read once a later one was answered", async () => {
      signal(true)
      await pass(0)
      answer = null
      signal(true)
      await pass(2 * READ_AGAIN_DELAY)

      expect(reads()).toBe(2)
    })

    it("does not repeat a read the server refused", async () => {
      answer = () => json(404)
      signal(true)
      await pass(2 * READ_AGAIN_DELAY)

      expect(reads()).toBe(1)
    })

    it("leaves it to the next subscription once the channel is down", async () => {
      signal(true)
      await pass(0)
      cable.callbacks.disconnected()
      await pass(2 * READ_AGAIN_DELAY)
      signal(true)
      await pass(2 * READ_AGAIN_DELAY)

      expect(reads()).toBe(2)
    })

    it("stops when the page is left", async () => {
      signal(true)
      await pass(0)
      controller.disconnect()
      await pass(2 * READ_AGAIN_DELAY)

      expect(reads()).toBe(1)
    })

    it("repeats it on a page that only shows the game", async () => {
      cable.callbacks.received({ scope: "writer", writer: mafhost })
      await pass(2 * READ_AGAIN_DELAY)

      expect(reads()).toBe(3)
    })
  })
})
