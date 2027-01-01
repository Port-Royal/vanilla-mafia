import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"
import LiveProtocolController from "../../../app/javascript/controllers/live_protocol_controller.js"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"

// Two tabs of one browser: two consoles over one localStorage and one server. Each is clicked inside its own element,
// as a key pressed here would reach both.
const channels = vi.hoisted(() => [])

vi.mock("@rails/actioncable", () => ({
  createConsumer: () => ({
    subscriptions: {
      create: (_params, callbacks) => {
        channels.push(callbacks)
        return { unsubscribe() {} }
      }
    }
  })
}))

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))
const GROUPS = ["review", "filter", "summary", "sheet", "connection", "common", "strip", "roles", "deal", "speech", "vote", "night", "best", "leaving", "finish", "results", "out", "actions", "pending", "log", "errors"]
const texts = Object.fromEntries(GROUPS.map((group) => [group, new Proxy({}, { get: (_target, name) => `${group}.${String(name)}` })]))
texts.writer = {
  read_only_api: "mafhost leads", read_only_hint: "view only", take_over_finished: "finished", take_over: "take over", take_back: "take back",
  confirm_title: "sure?", confirm_text: "%{writer} stops", cancel: "cancel", taking_over: "taking", name_api: "%{device}", name_web: "%{user}",
  lost: "lost to %{writer}", dropped_one: "%{count} dropped", dropped_other: "%{count} dropped",
  take_over_offline: "offline", take_over_failed: "failed", take_over_unread: "unread",
  here: { lost: "changed in another tab", moved: "moved to another tab", take_back: "continue here" }
}
const journal = [{ type: "finish_deal", mode: "static", seats: [5], text: "план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }].reduce((done, action, index) =>
  [...done, ...decide(replay(players, done), action).events.map((event) => ({ ...event, action_id: `a${index}` }))], [])
const QUEUE = "live_protocol_queue_1"
const TAB = "live_protocol_queue_1_tab"
const me = { kind: "web", user: "Анна", claimed_at: "2026-12-02T14:00:00.000Z", web_id: "my-browser", user_id: 7 }
const mafhost = { kind: "api_token", device: "Pixel", user: "Mr. Wolf", claimed_at: "2026-12-02T15:00:00.000Z" }

class TestController extends LiveProtocolController {
  get textsValue() { return texts }
}

describe("LiveProtocolController in two tabs of one browser", () => {
  let application
  let server
  let first
  let second

  const settle = async (ms = 0) => {
    for (let step = 0; step < 5; step += 1) {
      await new Promise((resolve) => { setImmediate(resolve) })
      await vi.advanceTimersByTimeAsync(step === 0 ? ms : 0)
    }
  }
  const answer = (status, body = {}) => new Response(JSON.stringify(body), { status })
  const respond = (url, method, body) => {
    if (url === "/journal") return answer(200, { players, events: server.events, writer: server.writer, finished: server.finished, finishes_count: 0 })
    if (url === "/writer") {
      server.writer = me
      return answer(200, { writer: me })
    }
    if (server.writer !== me) return answer(409, { writer: server.writer })
    if (server.finished) return answer(409)
    if (method === "DELETE") server.events = server.events.filter((event) => !url.endsWith(event.action_id))
    else server.events = [...server.events, ...body.events.filter(({ client_id }) => !server.events.some((event) => event.client_id === client_id))]
    return answer(200)
  }
  const open = async () => {
    const element = document.createElement("div")
    const values = { players, events: server.events, writer: server.writer, finished: server.finished, "game-id": 1, "user-id": 7, "finishes-count": 0, "events-url": "/events", "journal-url": "/journal", "writer-url": "/writer", "after-finish-url": "#form" }
    Object.entries(values).forEach(([name, value]) => { element.setAttribute(`data-live-protocol-${name}-value`, typeof value === "string" ? value : JSON.stringify(value)) })
    element.dataset.controller = "live-protocol"
    document.body.append(element)
    await settle()
    const tab = application.getControllerForElementAndIdentifier(element, "live-protocol")
    tab.channel = channels.at(-1)
    return tab
  }
  // A browser tells its other tabs of a change in the storage, never the tab that made it.
  const hearStorage = (key = TAB) => window.dispatchEvent(new StorageEvent("storage", { key }))
  const speak = (tab, seat) => tab.element.querySelector(`[data-seat="${seat}"]`).click()
  const press = (tab, selector) => tab.element.querySelector(selector).click()
  const title = (tab) => tab.element.querySelector(".lp-writer-title")?.textContent
  const records = (tab) => tab.element.querySelector("#lp-work") !== null
  const added = (list) => list.slice(journal.length).map((event) => event.actor_seat ?? event.target_seats[0])
  const shown = (tab) => added(tab.events)
  const stored = () => added([...journal, ...JSON.parse(window.localStorage.getItem(QUEUE) ?? "[]").flatMap((item) => item.events ?? [])])

  beforeEach(async () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] })
    window.localStorage.clear()
    window.localStorage.setItem("live_protocol_writer_1", "my-browser")
    channels.length = 0
    server = { events: journal, writer: me, finished: false, online: true, requests: [] }
    vi.stubGlobal("fetch", vi.fn(async (url, { method = "GET", body } = {}) => {
      if (!server.online || url === server.down) throw new TypeError("offline")
      server.requests.push(`${method} ${url}`)
      if (server.held) await server.held
      return respond(url, method, body && JSON.parse(body))
    }))
    application = Application.start()
    application.register("live-protocol", TestController)
    first = await open()
  })

  afterEach(async () => {
    window.localStorage.clear()
    application.controllers.forEach((controller) => controller.queue.discard())
    teardown(application)
    vi.useRealTimers()
    vi.unstubAllGlobals()
  })

  describe("when both record offline", () => {
    beforeEach(async () => {
      second = await open()
      server.online = false
      speak(first, 3)
      speak(second, 4)
      await settle()
    })

    it("keeps every action that either of them shows as recorded", () => {
      expect(stored()).toEqual(expect.arrayContaining([...shown(first), ...shown(second)]))
    })

    // The storage event is late here: the click itself finds the other tab.
    it("records in the tab opened last only", () => {
      expect([shown(first), shown(second), title(first), records(first), records(second)]).toEqual([[], [4], "moved to another tab", false, true])
    })
  })

  describe("when a second tab opens while the first has unsent actions", () => {
    beforeEach(async () => {
      server.online = false
      speak(first, 3)
      await settle()
      second = await open()
      hearStorage()
      await settle()
    })

    it("shows them in the second tab", () => {
      expect([shown(second), stored()]).toEqual([[3], [3]])
    })

    it("stops the first tab at once and says why", () => {
      expect([title(first), first.element.querySelector(".lp-writer-hint").textContent, records(first)]).toEqual(["moved to another tab", "view only", false])
    })

    it("keeps the second tab recording", () => {
      expect([title(second), records(second)]).toEqual([undefined, true])
    })

    it("sends each of them once the network is back, in order", async () => {
      speak(second, 4)
      server.online = true
      await settle(9000)

      expect([added(server.events), stored()]).toEqual([[3, 4], []])
    })

    it("sends nothing from the first tab any more", async () => {
      second.element.remove()
      second.queue.discard()
      server.online = true
      await settle(9000)

      expect(server.requests.filter((request) => request !== "GET /journal")).toEqual([])
    })

    it("sends them from the first tab after one look at the journal if the judge goes on there", async () => {
      second.element.remove()
      await settle(9000)
      server.online = true
      server.requests = []
      press(first, "[data-writer='here']")
      await settle()

      expect([server.requests, added(server.events), stored()]).toEqual([["GET /journal", "POST /events"], [3], []])
    })

    it("tells what the finished game refused if it was finished before the judge goes on in the first", async () => {
      second.element.remove()
      await settle(9000)
      server.online = true
      server.finished = true
      server.requests = []
      press(first, "[data-writer='here']")
      await settle()

      expect([server.requests.slice(0, 2), title(first), stored(), first.element.querySelector("[data-writer='ask_discard']") !== null]).toEqual([["GET /journal", "POST /events"], "finished", [3], true])
    })

    describe("and the judge goes on in the first before its journal can be read", () => {
      beforeEach(async () => {
        second.element.remove()
        await settle(9000)
        server.online = true
        server.down = "/journal"
        server.requests = []
        press(first, "[data-writer='here']")
        await settle()
      })

      it("records there at once but sends nothing yet", () => {
        expect([records(first), title(first), shown(first), server.requests]).toEqual([true, undefined, [3], []])
      })

      it("sends what waited once the journal is read", async () => {
        server.down = null
        await settle(9000)

        expect([server.requests.slice(0, 2), added(server.events)]).toEqual([["GET /journal", "POST /events"], [3]])
      })
    })

    it("can go on in either tab again and again", async () => {
      server.online = true
      for (const tab of [first, second, first]) {
        hearStorage()
        await settle()
        press(tab, "[data-writer='here']")
        await settle()
      }

      expect([records(first), title(first)]).toEqual([true, undefined])
    })

    describe("and the judge goes on in the first with no connection", () => {
      beforeEach(async () => {
        speak(second, 4)
        press(first, "[data-writer='here']")
        await settle()
        hearStorage()
        speak(first, 6)
        await settle()
      })

      it("records there, with everything the second tab had", () => {
        expect([shown(first), stored(), title(first), records(second)]).toEqual([[3, 4, 6], [3, 4, 6], undefined, false])
      })

      it("loses nothing when the network is back", async () => {
        server.online = true
        await settle(9000)

        expect([added(server.events), stored(), shown(first), title(first)]).toEqual([[3, 4, 6], [], [3, 4, 6], undefined])
      })

      it("loses nothing when the page is reloaded", async () => {
        first.element.remove()
        first = await open()

        expect(shown(first)).toEqual([3, 4, 6])
      })
    })
  })

  describe("when the second tab has recorded and the judge goes back to the first", () => {
    beforeEach(async () => {
      second = await open()
      hearStorage()
      speak(second, 4)
      await settle()
    })

    it("follows the second tab in the first", async () => {
      first.channel.received({ scope: "journal" })
      await settle()

      expect([shown(first), title(first)]).toEqual([[4], "moved to another tab"])
    })

    it("shows the journal as it is before the first records again", async () => {
      press(first, "[data-writer='here']")
      await settle()
      speak(first, 6)
      await settle()

      expect([shown(first), added(server.events), title(first), records(first)]).toEqual([[4, 6], [4, 6], undefined, true])
    })

    it("asks the server for the journal only", async () => {
      server.requests = []
      press(first, "[data-writer='here']")
      await settle()

      expect(server.requests).toEqual(["GET /journal"])
    })

    it("turns the button off until the journal is read", async () => {
      server.held = new Promise(() => {})
      press(first, "[data-writer='here']")
      await settle()

      expect([first.element.querySelector("[data-writer='here']").disabled, records(first)]).toEqual([true, false])
    })

    it("tells who leads if MafHost took the game meanwhile", async () => {
      server.writer = mafhost
      press(first, "[data-writer='here']")
      await settle()

      expect([title(first), records(first)]).toEqual(["mafhost leads", false])
    })
  })

  describe("when the first tab has one action on its way and one waiting as the second opens", () => {
    let release

    beforeEach(async () => {
      server.held = new Promise((resolve) => { release = resolve })
      speak(first, 3)
      speak(first, 4)
      second = await open()
      first.hint = "old hint"
    })

    it("empties the queue of the first tab at once", () => {
      hearStorage()

      expect([first.queue.items, first.hint, stored()]).toEqual([[], "", [3, 4]])
    })

    it("stops the first tab when its answer comes, even without the storage event", async () => {
      release()
      await settle()

      expect([title(first), added(server.events)]).toEqual(["moved to another tab", [3, 4]])
    })

    it("reads no journal for a page that was left", async () => {
      first.element.remove()
      await settle()
      release()
      await settle()

      expect([first.elsewhere, server.requests.filter((request) => request === "GET /journal")]).toEqual([true, []])
    })
  })

  it("stops a first tab that missed the storage event once it reads the journal, though nothing changed in it", async () => {
    second = await open()
    first.channel.connected()
    await settle()

    expect([title(first), records(first)]).toEqual(["moved to another tab", false])
  })

  it("reads the journal in the first tab as it stops", async () => {
    second = await open()
    speak(second, 4)
    await settle()
    hearStorage()
    await settle()

    expect(shown(first)).toEqual([4])
  })

  it("has nothing to report in a review once the second tab has the refused actions", async () => {
    server.finished = true
    speak(first, 3)
    await settle()
    first.element.remove()
    first = await open()
    second = await open()
    hearStorage()
    await settle()

    expect([first, second].map((tab) => tab.element.querySelector(".lp-status").textContent)).toEqual(["connection.saved", "connection.rejected_finished"])
  })

  describe("when the first tab slept and missed the storage event", () => {
    beforeEach(async () => {
      second = await open()
      speak(second, 4)
      await settle()
    })

    it("does not record the key pressed in it", () => {
      document.dispatchEvent(new KeyboardEvent("keydown", { code: "KeyS", bubbles: true }))

      expect([title(first), first.ui.action ?? null, records(second)]).toEqual(["moved to another tab", null, true])
    })

    it("stops once it reads the journal", async () => {
      first.channel.connected()
      await settle()

      expect([title(first), shown(first)]).toEqual(["moved to another tab", [4]])
    })

    it("ignores a change of another key", () => {
      hearStorage(QUEUE)

      expect(records(first)).toBe(true)
    })

    it("no longer listens once left", async () => {
      first.element.remove()
      await settle()
      server.requests = []
      hearStorage()
      await settle()

      expect([first.elsewhere, server.requests]).toEqual([false, []])
    })
  })

  describe("when the finish of the first tab is on its way as the second opens", () => {
    let release

    beforeEach(async () => {
      server.held = new Promise((resolve) => { release = resolve })
      first.perform({ type: "finish_game", result: "draw" })
      second = await open()
      hearStorage()
      release()
      await settle()
    })

    it("keeps the first tab from opening the protocol form", () => {
      expect([first.finishing, window.location.hash]).toEqual([false, ""])
    })

    it("saves the finish once", () => {
      expect(server.events.filter((event) => event.kind === "game_finished")).toHaveLength(1)
    })
  })

  describe("when both show a game MafHost leads", () => {
    beforeEach(async () => {
      server.writer = mafhost
      first.element.remove()
      first = await open()
      second = await open()
      hearStorage()
      await settle()
    })

    it("tells who leads in both", () => {
      expect([title(first), title(second)]).toEqual(["mafhost leads", "mafhost leads"])
    })

    it("records in the tab that takes the game over", async () => {
      press(first, "[data-writer='take_over']")
      press(first, "[data-writer='confirm']")
      await settle()
      hearStorage()
      second.channel.received({ scope: "writer", writer: me })
      await settle()

      expect([records(first), records(second), title(second)]).toEqual([true, false, "moved to another tab"])
    })

    describe("and the second tab slept with an action it had not sent", () => {
      beforeEach(async () => {
        window.localStorage.setItem(QUEUE, JSON.stringify([{ type: "post", events: [{ ...journal.at(-1), client_id: "old", action_id: "old" }] }]))
        press(first, "[data-writer='take_over']")
        press(first, "[data-writer='confirm']")
        await settle()
      })

      it("says that the action is dropped and does not write it on the journal of MafHost", () => {
        expect([title(first), first.element.querySelector(".lp-writer-hint").textContent, server.events, stored()]).toEqual(["lost to Pixel", "1 dropped", journal, []])
      })

      it("records after the judge takes the game back", async () => {
        press(first, "[data-writer='take_over']")
        press(first, "[data-writer='confirm']")
        await settle()

        expect([records(first), title(first)]).toEqual([true, undefined])
      })
    })
  })

  describe("when MafHost took the game from the first tab before the second opens", () => {
    beforeEach(async () => {
      server.writer = mafhost
      first.channel.received({ scope: "writer", writer: mafhost })
      await settle()
      second = await open()
      hearStorage()
      await settle()
    })

    it("still tells who took it", () => {
      expect(title(first)).toBe("lost to Pixel")
    })

    it("can take it back in the first tab", async () => {
      press(first, "[data-writer='take_over']")
      press(first, "[data-writer='confirm']")
      await settle()

      expect([records(first), title(first)]).toEqual([true, undefined])
    })
  })

  describe("when the game is finished with actions it refused", () => {
    beforeEach(async () => {
      server.finished = true
      speak(first, 3)
      await settle()
      second = await open()
      await settle()
    })

    it("offers to delete them in the second tab only", async () => {
      press(first, "[data-tab='sheet']")
      await settle()

      expect([first, second].map((tab) => tab.element.querySelector("[data-writer='ask_discard']") !== null)).toEqual([false, true])
    })

    it("deletes nothing from the first tab", async () => {
      press(first, "[data-writer='ask_discard']")
      await settle()

      expect([first.discarding, stored()]).toEqual([false, [3]])
    })

    it("records in the second tab only once the result is reset", async () => {
      hearStorage()
      server.finished = false
      first.channel.received({ scope: "journal" })
      second.channel.received({ scope: "journal" })
      await settle()

      expect([title(first), records(second), added(server.events)]).toEqual(["moved to another tab", true, [3]])
    })
  })
})
