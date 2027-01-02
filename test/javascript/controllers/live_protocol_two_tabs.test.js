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
  discard: "delete", discard_title: "delete?", discard_text_one: "%{count} goes", discard_text_other: "%{count} go", discard_confirm: "yes",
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
    if (url === "/journal") return answer(200, { players: server.players, events: server.events, writer: server.writer, finished: server.finished, finishes_count: 0 })
    if (url === "/writer") {
      server.writer = me
      return answer(200, { writer: me })
    }
    if (server.writer !== me) return answer(409, { writer: server.writer })
    if (server.finished) return answer(409)
    if (method === "DELETE") {
      server.deleted.push(...server.events.filter((event) => url === `/events/${event.action_id}`))
      server.events = server.events.filter((event) => url !== `/events/${event.action_id}`)
    } else server.events = [...server.events, ...body.events.filter(({ client_id }) => ![...server.events, ...server.deleted].some((event) => event.client_id === client_id))]
    return answer(200)
  }
  // `rendered`: what the page shows of the server, if that changed between the render and the start of the page.
  const open = async (rendered = {}) => {
    const element = document.createElement("div")
    const values = { players: server.players, events: server.events, writer: server.writer, finished: server.finished, "game-id": 1, "user-id": 7, "finishes-count": 0, ...rendered, "events-url": "/events", "journal-url": "/journal", "writer-url": "/writer", "after-finish-url": "#form" }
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
  const goOn = async (tab) => {
    hearStorage()
    press(tab, "[data-writer='here']")
    await settle()
    hearStorage()
  }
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
    server = { players, events: journal, deleted: [], writer: me, finished: false, online: true, requests: [] }
    vi.stubGlobal("fetch", vi.fn(async (url, { method = "GET", body } = {}) => {
      if (!server.online || url === server.down) throw new TypeError("offline")
      server.requests.push(`${method} ${url}`)
      if (server.held) await server.held
      const response = respond(url, method, body && JSON.parse(body))
      if (server.losing) throw new TypeError("no answer")
      return response
    }))
    application = Application.start()
    application.register("live-protocol", TestController)
    first = await open()
  })

  afterEach(async () => {
    window.localStorage.clear()
    application.controllers.forEach((controller) => controller.queue.discard())
    teardown(application)
    window.location.hash = ""
    vi.restoreAllMocks()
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

  describe("when the second tab undoes an action of the first with no connection", () => {
    beforeEach(async () => {
      second = await open()
      await goOn(first)
      server.online = false
      speak(first, 3)
      await settle()
      await goOn(second)
      second.undo()
      await goOn(first)
      speak(first, 6)
    })

    it("does not bring it back in the first tab", () => {
      expect(shown(first)).toEqual([6])
    })

    it("saves what was recorded after it, and only that", async () => {
      server.online = true
      await settle(9000)

      expect([added(server.events), shown(first), title(first)]).toEqual([[6], [6], undefined])
    })
  })

  // The first tab never heard of it: the network went before the channel told.
  it("goes on offline from what the second tab showed, with what only that tab knows is saved", async () => {
    second = await open()
    hearStorage()
    await settle()
    speak(second, 4)
    await settle()
    server.online = false
    await goOn(first)
    speak(first, 6)
    const offline = shown(first)
    server.online = true
    await settle(9000)

    expect([offline, added(server.events), shown(first), title(first)]).toEqual([[4, 6], [4, 6], [4, 6], undefined])
  })

  it("goes on offline from the journal the second tab has read", async () => {
    second = await open()
    hearStorage()
    await settle()
    server.events = [...server.events, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    second.channel.connected()
    await settle()
    server.online = false
    await goOn(first)

    expect(shown(first)).toEqual([8])
  })

  it("reads the journal again after going on without it, even with nothing to send", async () => {
    second = await open()
    first.channel.connected()
    await settle()
    speak(second, 4)
    await settle()
    server.down = "/journal"
    press(first, "[data-writer='here']")
    await settle()
    const unread = [shown(first), records(first)]
    server.events = [...journal, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    server.down = null
    await settle(9000)

    expect([unread, shown(first)]).toEqual([[[4], true], [8]])
  })

  it("does not repeat a refused read after going on without the journal", async () => {
    second = await open()
    first.channel.connected()
    await settle()
    hearStorage()
    await settle()
    const read = vi.spyOn(first, "fetchJson").mockImplementation(async () => answer(403))
    press(first, "[data-writer='here']")
    await settle()
    await settle(9000)

    expect([records(first), read.mock.calls.length]).toEqual([true, 1])
  })

  it("does not bring back any of the actions the second tab undid with no connection", async () => {
    second = await open()
    await goOn(first)
    server.online = false
    speak(first, 3)
    speak(first, 5)
    await settle()
    await goOn(second)
    second.undo()
    await goOn(first)
    speak(first, 6)
    server.online = true
    await settle(9000)

    expect([added(server.events), shown(first), title(first)]).toEqual([[3, 6], [3, 6], undefined])
  })

  it("goes on offline from its own journal when it read that after the second tab last recorded", async () => {
    second = await open()
    hearStorage()
    second.element.remove()
    await settle(50)
    server.events = [...server.events, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    await new Promise((resolve) => { setImmediate(resolve) })
    vi.spyOn(Date, "now").mockReturnValue(Date.now() + 1000)
    first.channel.received({ scope: "journal" })
    await settle()
    server.online = false
    press(first, "[data-writer='here']")
    await settle()

    expect(shown(first)).toEqual([8])
  })

  it("deletes an action undone in the second tab when only its answer was lost in the first", async () => {
    second = await open()
    await goOn(first)
    server.losing = true
    speak(first, 3)
    await settle()
    server.losing = false
    server.online = false
    await goOn(second)
    second.undo()
    server.online = true
    await settle(9000)
    speak(second, 6)
    await settle()

    expect([added(server.events), shown(second), title(second)]).toEqual([[6], [6], undefined])
  })

  it("deletes an action undone after the recording came back while its first request is still on its way", async () => {
    let release
    second = await open()
    await goOn(first)
    server.held = new Promise((resolve) => { release = resolve })
    speak(first, 3)
    server.held = null
    server.down = "/events"
    await goOn(second)
    await goOn(first)
    first.undo()
    server.down = null
    await settle(9000)
    release()
    await settle()

    expect([added(server.events), shown(first)]).toEqual([[], []])
  })

  it("asks the server to delete a finish undone in the second tab, as the first may have sent it", async () => {
    second = await open()
    await goOn(first)
    server.held = new Promise(() => {})
    first.perform({ type: "finish_game", result: "draw" })
    server.held = null
    server.down = "/journal"
    await goOn(second)
    second.undo()

    expect(second.queue.items).toEqual([expect.objectContaining({ type: "delete", finish: true })])
  })

  // The page was rendered before the last action of the first tab was saved.
  it("keeps the unsent actions of the first tab when the second was rendered on an older journal", async () => {
    const rendered = server.events
    speak(first, 3)
    await settle()
    server.down = "/events"
    speak(first, 4)
    await settle()
    const current = server.events
    server.events = rendered
    second = await open()
    server.events = current
    second.channel.connected()
    await settle()

    expect([shown(second), records(second), title(second)]).toEqual([[3, 4], true, undefined])
  })

  describe("when a page was rendered before the last change of the tab that records was saved", () => {
    const later = { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }
    const hint = (tab) => tab.element.querySelector(".lp-writer-hint")?.textContent
    const read = async (tab) => {
      tab.channel.connected()
      await settle()
    }

    describe("and the first tab has another action unsent", () => {
      beforeEach(async () => {
        speak(first, 3)
        await settle()
        server.down = "/events"
        speak(first, 4)
        await settle()
      })

      it("shows both before it reads the journal", async () => {
        second = await open({ events: journal })

        expect(shown(second)).toEqual([3, 4])
      })

      it("keeps everything when the judge records before the journal is read", async () => {
        second = await open({ events: journal })
        speak(second, 6)
        await read(second)
        server.down = null
        await settle(9000)

        expect([added(server.events), shown(second), title(second)]).toEqual([[3, 4, 6], [3, 4, 6], undefined])
      })

      it("keeps everything when the only tab is reloaded", async () => {
        first.element.remove()
        first = await open({ events: journal })
        speak(first, 6)
        await read(first)

        expect([shown(first), stored(), title(first)]).toEqual([[3, 4, 6], [4, 6], undefined])
      })

      it("undoes the actions of the first tab, the saved one too", async () => {
        second = await open({ events: journal })
        second.undo()
        second.undo()
        speak(second, 6)
        await read(second)
        server.down = null
        await settle(9000)

        expect([added(server.events), shown(second), title(second)]).toEqual([[6], [6], undefined])
      })

      it("still drops them and says so when others wrote meanwhile", async () => {
        server.events = [...server.events, later]
        second = await open({ events: journal })
        speak(second, 6)
        await read(second)

        expect([shown(second), stored(), title(second), hint(second)]).toEqual([[3, 8], [], "changed in another tab", "2 dropped"])
      })

      it("still drops them and says so when MafHost took the game meanwhile", async () => {
        server.writer = mafhost
        second = await open({ events: journal, writer: me })
        speak(second, 6)
        await read(second)

        expect([shown(second), stored(), title(second), hint(second)]).toEqual([[3], [], "lost to Pixel", "2 dropped"])
      })

      it("shows the unsent one on the journal it has when the storage had no room for the copy", async () => {
        window.localStorage.removeItem(`${QUEUE}_shown`)
        second = await open({ events: journal })
        const opened = shown(second)
        await read(second)

        expect([opened, shown(second)]).toEqual([[4], [3, 4]])
      })
    })

    it("keeps the first action recorded in it when nothing was unsent", async () => {
      speak(first, 3)
      await settle()
      second = await open({ events: journal })
      server.down = "/events"
      speak(second, 6)
      await read(second)

      expect([shown(second), stored(), title(second)]).toEqual([[3, 6], [6], undefined])
    })

    it("shows what the first tab recorded in place of an action it has undone", async () => {
      speak(first, 3)
      await settle()
      const { events } = server
      first.undo()
      speak(first, 5)
      await settle()
      second = await open({ events })

      expect(shown(second)).toEqual([5])
    })

    it("shows no finish that is gone from the queue as the result was reset", async () => {
      server.down = "/events"
      speak(first, 3)
      first.perform({ type: "finish_game", result: "draw" })
      await settle()
      second = await open({ "finishes-count": 1 })

      expect([shown(second), second.state.stage === "finished", records(second)]).toEqual([[3], false, true])
    })

    it("shows an unsent finish of the first tab after the saved action", async () => {
      speak(first, 3)
      await settle()
      server.down = "/events"
      first.perform({ type: "finish_game", result: "draw" })
      await settle()
      second = await open({ events: journal })

      expect(second.events.slice(journal.length).map((event) => event.kind)).toEqual([first.events.at(-2).kind, "game_finished"])
    })
  })

  describe("when a page opens on a journal the first tab does not know", () => {
    const later = { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }

    beforeEach(async () => {
      speak(first, 3)
      await settle()
    })

    it.each([
      ["another writer leads", { writer: mafhost }],
      ["another writer released the game", { writer: { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" } }],
      ["the game is finished", { writer: null, finished: true }]
    ])("shows that journal when %s", async (_name, rendered) => {
      second = await open({ events: [...journal, later], ...rendered })

      expect(shown(second)).toEqual([8])
    })
  })

  // What this browser showed before MafHost wrote on must not come back once the browser has the game again.
  describe("when a page is reloaded after a take over whose journal was not read", () => {
    const later = { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }
    const back = { ...me, claimed_at: "2026-12-02T16:00:00.000Z" }
    const mafhostWrites = () => {
      server.writer = mafhost
      server.events = [...server.events, later]
      server.down = "/journal"
    }
    const takeOver = async (tab) => {
      press(tab, "[data-writer='take_over']")
      press(tab, "[data-writer='confirm']")
      await settle()
      server.writer = back
      tab.element.remove()
      await settle()
    }

    it("does not show the action it reported as dropped", async () => {
      server.online = false
      speak(first, 3)
      await settle()
      server.online = true
      mafhostWrites()
      first.channel.received({ scope: "writer", writer: mafhost })
      await settle()
      const notice = first.element.querySelector(".lp-writer-hint").textContent
      await takeOver(first)
      first = await open()

      expect([notice, shown(first), records(first)]).toEqual(["1 dropped", [8], true])
    })

    it("does not show the older journal of another tab", async () => {
      second = await open()
      hearStorage()
      speak(second, 4)
      await settle()
      second.element.remove()
      mafhostWrites()
      server.down = null
      first.channel.received({ scope: "writer", writer: mafhost })
      await settle()
      server.down = "/journal"
      await takeOver(first)
      first = await open()

      expect([shown(first), records(first)]).toEqual([[4, 8], true])
    })
  })

  it("leaves no copy with dropped actions to a tab that goes on offline", async () => {
    second = await open()
    hearStorage()
    await settle()
    server.online = false
    speak(second, 4)
    await settle()
    second.channel.received({ scope: "writer", writer: mafhost })
    await settle()
    await goOn(first)

    expect([shown(first), stored()]).toEqual([[], []])
  })

  it("goes on offline from the journal it read under a later claim than the other tab knows of", async () => {
    second = await open()
    hearStorage()
    speak(second, 4)
    await settle()
    server.writer = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
    server.events = [...server.events, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    first.channel.received({ scope: "journal" })
    await settle()
    server.online = false
    speak(second, 6)
    await settle()
    await goOn(first)

    expect(shown(first)).toEqual([4, 8, 6])
  })

  it("goes on offline from the copy of a tab that had not read of its own first claim yet", async () => {
    server.writer = null
    first.element.remove()
    first = await open()
    second = await open()
    server.writer = me
    hearStorage()
    await settle()
    speak(second, 4)
    await settle()
    server.online = false
    await goOn(first)

    expect(shown(first)).toEqual([4])
  })

  it("goes on offline in a game nobody has led yet", async () => {
    server.writer = null
    first.element.remove()
    first = await open()
    second = await open()
    hearStorage()
    await settle()
    server.online = false
    speak(second, 4)
    await settle()
    await goOn(first)

    expect([shown(first), records(first)]).toEqual([[4], true])
  })

  // The first tab still shows its unsent action: it could not read the journal since it stopped.
  it("goes on offline from the journal the second tab read after it dropped what was unsent", async () => {
    server.down = "/events"
    speak(first, 3)
    await settle()
    second = await open()
    server.down = "/journal"
    hearStorage()
    await settle()
    server.down = null
    server.writer = mafhost
    second.channel.received({ scope: "writer", writer: mafhost })
    await settle()
    const notice = second.element.querySelector(".lp-writer-hint").textContent
    server.online = false
    await goOn(first)

    expect([notice, shown(first)]).toEqual(["1 dropped", []])
  })

  // MafHost wrote on under the same claim and released the game.
  it("shows the journal it was rendered with when the copy is what a page read while MafHost led", async () => {
    server.writer = mafhost
    first.element.remove()
    first = await open()
    const events = [...journal, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    second = await open({ events, writer: { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" } })

    expect([shown(second), records(second)]).toEqual([[8], true])
  })

  describe("when the recording tab claims the game with its first action", () => {
    const reclaimed = { ...me, claimed_at: "2026-12-02T16:00:00.000Z" }

    it.each([
      ["nobody led before", null],
      ["MafHost released before", { ...mafhost, released_at: "2026-12-02T15:30:00.000Z" }]
    ])("keeps its copy for a page rendered under that claim and for an older one, if %s", async (_name, writer) => {
      server.writer = writer
      first.element.remove()
      first = await open()
      server.writer = reclaimed
      vi.stubGlobal("fetch", vi.fn(async (url, { method = "GET", body } = {}) => {
        if (url === "/journal") return answer(200, { players, events: server.events, writer: server.writer, finished: false, finishes_count: 0 })
        if (method === "POST" && body && url === "/events") server.events = [...server.events, ...JSON.parse(body).events]
        return answer(200)
      }))
      speak(first, 3)
      await settle()
      first.channel.received({ scope: "writer", writer: reclaimed })
      await settle()
      const copy = window.localStorage.getItem(`${QUEUE}_shown`)
      second = await open({ events: journal, writer: reclaimed })
      const under = shown(second)
      window.localStorage.setItem(`${QUEUE}_shown`, copy)
      second = await open({ events: journal, writer })

      expect([under, shown(second)]).toEqual([[3], [3]])
    })
  })

  // The page that took the game over shows what it had read before MafHost wrote on.
  it("shows the journal it was rendered with after a take over whose journal was not read", async () => {
    server.writer = mafhost
    first.element.remove()
    first = await open()
    server.events = [...journal, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    server.down = "/journal"
    press(first, "[data-writer='take_over']")
    press(first, "[data-writer='confirm']")
    await settle()
    server.writer = { ...me, claimed_at: "2026-12-02T16:00:00.000Z" }
    second = await open()

    expect([shown(second), records(second)]).toEqual([[8], true])
  })

  it("shows the players as the page has them on the copied journal", async () => {
    const renamed = players.map((player) => ({ ...player, name: `new ${player.seat}`, role_code: "sheriff" }))
    speak(first, 3)
    await settle()
    second = await open({ events: journal, players: renamed })

    expect([shown(second), second.players]).toEqual([[3], renamed])
  })

  // Before the roles are assigned in the journal, they are those of the protocol form.
  describe("when a page goes on from the copy after a role was changed on the protocol form", () => {
    const changed = players.map((player) => ({ ...player, role_code: player.seat === 5 ? "sheriff" : null }))
    const assign = { type: "assign_roles", seats: [1, 3, 4, 2] }
    const role = (tab, seat) => tab.state.players[seat].role
    const kinds = (events) => events.map((event) => event.kind)
    const read = async (tab) => {
      tab.channel.connected()
      await settle()
    }

    beforeEach(async () => {
      server.events = []
      first.element.remove()
      window.localStorage.removeItem(`${QUEUE}_shown`)
      first = await open()
      first.perform({ type: "finish_deal", mode: "static", seats: [5], text: "план" })
      await settle()
      server.players = changed
      second = await open({ events: [] })
    })

    it("shows the role once it reads the journal and keeps the seats chosen so far", async () => {
      second.ui = { ...second.ui, reveal: true, marks: [7] }
      await read(second)

      expect([second.element.querySelector("[data-role]")?.dataset.role, second.ui.marks, kinds(second.events)]).toEqual(["sheriff", [7], ["deal"]])
    })

    it("takes the role after a reload too", async () => {
      second.element.remove()
      second = await open({ events: [] })
      await read(second)

      expect([role(second, 5), kinds(second.events)]).toEqual(["sheriff", ["deal"]])
    })

    it("keeps the role when the roles are assigned before the journal is read and undone after it", async () => {
      second.perform(assign)
      await read(second)
      second.undo()

      expect([role(second, 5), kinds(second.events)]).toEqual(["sheriff", ["deal"]])
    })

    it("shows the assigned roles when the page was rendered before the assignment was saved", async () => {
      second.perform(assign)
      await settle()
      const reloaded = await open({ events: [] })

      expect([role(reloaded, 1), role(reloaded, 5), kinds(reloaded.events)]).toEqual(["don", "peace", ["deal", "roles"]])
    })

    it("keeps a role changed on the form after the assignment", async () => {
      second.perform(assign)
      await settle()
      const { events } = server
      speak(second, 3)
      await settle()
      const edited = players.map((player) => ({ ...player, role_code: player.seat === 6 ? "sheriff" : "peace" }))
      const reloaded = await open({ events, players: edited })

      expect([reloaded.players, kinds(reloaded.events)]).toEqual([edited, ["deal", "roles", "speaker"]])
    })

    it("shows no assigned roles when the page was rendered before their undo was saved", async () => {
      second.perform(assign)
      await settle()
      const { events } = server
      const assigned = players.map((player) => ({ ...player, role_code: events.at(-1).metadata.roles[player.seat] }))
      second.undo()
      await settle()
      const reloaded = await open({ events, players: assigned })

      expect([role(reloaded, 1), kinds(reloaded.events)]).toEqual([null, ["deal"]])
    })

    it("takes nothing from a journal that may be older than its claim on the way", async () => {
      const { events } = server
      let release
      second = await open({ events: [], writer: { ...mafhost, claimed_at: "2026-12-02T13:00:00.000Z", released_at: "2026-12-02T13:30:00.000Z" } })
      server.held = new Promise((resolve) => { release = resolve })
      second.perform(assign)
      server.held = null
      server.events = []
      await read(second)
      const claiming = kinds(second.events)
      server.events = events
      release()
      await settle()

      expect([claiming, kinds(second.events), kinds(server.events)]).toEqual([["deal", "roles"], ["deal", "roles"], ["deal", "roles"]])
    })

    it("keeps the roles that an unsent action has assigned", async () => {
      server.down = "/events"
      second.perform(assign)
      await read(second)

      expect([role(second, 1), role(second, 5), kinds(second.events), second.queue.items.length]).toEqual(["don", "peace", ["deal", "roles"], 1])
    })

    it.each([
      ["before the assignment was saved", { events: [], players: changed }],
      ["after the assignment was saved", {}]
    ])("does not bring back the roles of an action undone and still unsent in a page rendered %s", async (_name, rendered) => {
      second.perform(assign)
      await settle()
      const assigned = server.events.at(-1)
      server.players = players.map((player) => ({ ...player, role_code: assigned.metadata.roles[player.seat] }))
      server.down = `/events/${assigned.action_id}`
      second.undo()
      second = await open(rendered)
      const opened = role(second, 1)
      await read(second)

      expect([opened, role(second, 1), kinds(second.events), second.queue.items.length]).toEqual([null, null, ["deal"], 1])
    })
  })

  it("shows the page as the server rendered it when the journal is the same", async () => {
    const changed = players.map((player) => ({ ...player, name: `new ${player.seat}`, role_code: "sheriff" }))
    speak(first, 3)
    await settle()
    const events = server.events.map((event) => ({ ...event, position: 1 }))
    second = await open({ events, players: changed })

    expect([second.players, second.events]).toEqual([changed, events])
  })

  // Nobody led when the first tab recorded, and it never heard of a claim: others may have written since.
  it("shows the journal it was rendered with under a claim the copy knows nothing of", async () => {
    const events = [...journal, { ...journal.at(-1), client_id: "later", action_id: "later", actor_seat: 8 }]
    server.writer = null
    first.element.remove()
    first = await open()
    second = await open({ events, writer: me })

    expect(shown(second)).toEqual([8])
  })

  describe("when an action of the first tab never reached the storage", () => {
    const notice = (tab) => tab.element.querySelector("[role='alert']")?.textContent.trim()
    const refuse = (key) => {
      const { setItem } = Storage.prototype
      vi.spyOn(Storage.prototype, "setItem").mockImplementation(function (name, value) {
        if (name === key) throw new Error("quota")
        setItem.call(this, name, value)
      })
    }

    describe("as the storage is full", () => {
      beforeEach(async () => {
        server.online = false
        speak(first, 3)
        refuse(QUEUE)
        speak(first, 4)
        await settle()
      })

      it("says nothing while the first tab records: it still sends the action", () => {
        expect([notice(first), records(first)]).toEqual([undefined, true])
      })

      it("tells how many are dropped once a second tab records", async () => {
        second = await open()
        hearStorage()
        await settle()

        expect([notice(first), title(first), shown(second)]).toEqual(["1 dropped", "moved to another tab", [3]])
      })

      it("tells it on a finished game too", async () => {
        second = await open()
        server.online = true
        server.finished = true
        hearStorage()
        await settle()

        expect([notice(first), title(first)]).toEqual(["1 dropped", "finished"])
      })

      it("tells it no more once the first tab records again", async () => {
        second = await open()
        await goOn(first)

        expect([notice(first), records(first)]).toEqual([undefined, true])
      })

      it("tells nothing when the server has answered them", async () => {
        server.online = true
        await settle(9000)
        second = await open()
        hearStorage()
        await settle()

        expect([notice(first), title(first), added(server.events)]).toEqual([undefined, "moved to another tab", [3, 4]])
      })
    })

    it("tells of an action recorded just as the second tab took the queue", async () => {
      second = await open()
      vi.spyOn(first, "yieldToTab").mockReturnValueOnce(false)
      speak(first, 3)
      await settle()

      expect([notice(first), title(first)]).toEqual(["1 dropped", "moved to another tab"])
    })

    it("tells of an undo made just as the second tab took the queue", async () => {
      server.online = false
      speak(first, 3)
      speak(first, 4)
      second = await open()
      first.undo()
      hearStorage()
      await settle()

      expect([notice(first), shown(second)]).toEqual(["1 dropped", [3, 4]])
    })

    it("tells nothing when all of it was stored", async () => {
      server.online = false
      speak(first, 3)
      second = await open()
      hearStorage()
      await settle()

      expect([notice(first), title(first)]).toEqual([undefined, "moved to another tab"])
    })
  })

  describe("the copy of the screen for other tabs", () => {
    const copied = () => window.localStorage.getItem(`${QUEUE}_shown`) !== null

    it("stays while the game goes on, with nothing unsent too", async () => {
      speak(first, 3)
      await settle()

      expect([stored(), copied()]).toEqual([[], true])
    })

    it("goes once the finish is saved", async () => {
      server.online = false
      first.perform({ type: "finish_game", result: "draw" })
      const unsent = copied()
      server.online = true
      await settle(9000)

      expect([unsent, copied()]).toEqual([true, false])
    })

    it("goes once the game is finished elsewhere and comes back with its reset", async () => {
      server.finished = true
      first.channel.received({ scope: "journal", finished: true })
      await settle()
      const finished = copied()
      server.finished = false
      first.channel.received({ scope: "journal" })
      await settle()

      expect([finished, copied()]).toEqual([false, true])
    })

    it("stays with actions the finished game refused until the judge deletes them", async () => {
      server.finished = true
      speak(first, 3)
      await settle()
      const refused = copied()
      press(first, "[data-writer='ask_discard']")
      press(first, "[data-writer='discard']")

      expect([refused, copied()]).toEqual([true, false])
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

    it("keeps what the second tab recorded after taking the game back", async () => {
      press(second, "[data-writer='take_over']")
      press(second, "[data-writer='confirm']")
      await settle()
      first.channel.received({ scope: "writer", writer: me })
      await settle()
      server.down = "/events"
      speak(second, 4)
      await settle()
      press(first, "[data-writer='take_over']")
      press(first, "[data-writer='confirm']")
      await settle()

      expect([shown(first), stored(), records(first), title(first)]).toEqual([[4], [4], true, undefined])
    })

    it("leaves the recording to the second tab when the answer to a take over comes after the page was left", async () => {
      let release
      server.held = new Promise((resolve) => { release = resolve })
      press(first, "[data-writer='take_over']")
      press(first, "[data-writer='confirm']")
      first.element.remove()
      await settle()
      release()
      await settle()

      expect([first.queue.owned, second.queue.owned]).toEqual([false, true])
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
