import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"
import LiveProtocolController from "../../../app/javascript/controllers/live_protocol_controller.js"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"

const cable = vi.hoisted(() => ({ params: null, callbacks: null, unsubscribed: 0 }))

vi.mock("@rails/actioncable", () => ({
  createConsumer: () => ({
    subscriptions: {
      create: (params, callbacks) => {
        cable.params = params
        cable.callbacks = callbacks
        return { unsubscribe() { cable.unsubscribed += 1 } }
      }
    }
  })
}))

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))
const texts = new Proxy({}, { get: (_target, name) => (name === "seats" ? "" : new Proxy({}, { get: (_t, inner) => `${String(name)}.${String(inner)}` })) })
const actions = [{ type: "finish_deal", mode: "static", seats: [5], text: "план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
const journal = (list) => list.reduce((done, action, index) =>
  [...done, ...decide(replay(players, done), action).events.map((event) => ({ ...event, action_id: `a${index}` }))], [])
const events = journal(actions)
const deal = journal(actions.slice(0, 1))

const MY_ID = "my-browser"
const mafhost = { kind: "api_token", device: "Pixel", user: "Mr. Wolf", claimed_at: "2026-12-02T15:00:00.000Z" }
const me = { kind: "web", user: "Анна", claimed_at: "2026-12-02T14:00:00.000Z", web_id: MY_ID }
const queueKey = "live_protocol_queue_1"

class TestController extends LiveProtocolController {
  get textsValue() { return texts }
}

const json = (status, body) => Promise.resolve(new Response(body === undefined ? "" : JSON.stringify(body), { status }))
const flushPromises = async () => { for (let step = 0; step < 10; step += 1) await Promise.resolve() }
const tick = () => new Promise((resolve) => { setTimeout(resolve, 0) })

describe("LiveProtocolController and the writer of the game", () => {
  let application
  let controller
  let calls
  let respond

  const mount = async ({ writer = null, list = events } = {}) => {
    document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
      data-live-protocol-players-value='${JSON.stringify(players)}'
      data-live-protocol-events-value='${JSON.stringify(list)}'
      data-live-protocol-game-id-value="1"
      data-live-protocol-events-url-value="/events"
      data-live-protocol-journal-url-value="/journal"
      data-live-protocol-writer-url-value="/writer"
      data-live-protocol-writer-value='${JSON.stringify(writer)}'></div>`
    application = Application.start()
    application.register("live-protocol", TestController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("lp"), "live-protocol")
  }
  const press = (code, options = {}) => document.dispatchEvent(new KeyboardEvent("keydown", { code, bubbles: true, cancelable: true, ...options }))
  const click = (selector) => document.querySelector(selector).click()
  const suspect = (seat) => {
    press("KeyS")
    press(`Digit${seat}`)
    press("Enter")
  }
  const banner = () => document.querySelector(".lp-writer")
  const sent = (url) => calls.filter((call) => call.url === url)
  const queued = () => JSON.parse(window.localStorage.getItem(queueKey) ?? "[]")

  beforeEach(() => {
    window.localStorage.clear()
    window.localStorage.setItem("live_protocol_writer_1", MY_ID)
    cable.params = null
    cable.callbacks = null
    calls = []
    respond = () => new Promise(() => {})
    vi.stubGlobal("fetch", vi.fn((url, options = {}) => {
      calls.push({ url, method: options.method ?? "GET", headers: options.headers, body: options.body ? JSON.parse(options.body) : null })
      return respond(url, options)
    }))
  })

  afterEach(() => {
    teardown(application)
    vi.unstubAllGlobals()
  })

  describe("on a game nobody leads", () => {
    beforeEach(async () => {
      await mount()
      suspect(2)
    })

    it("writes", () => {
      expect(controller.events.at(-1).kind).toBe("suspect")
    })

    it("sends its writer id with every write", () => {
      expect(sent("/events").map((call) => call.body.writer_id)).toEqual([MY_ID])
    })

    it("shows no banner", () => {
      expect(banner()).toBeNull()
    })

    it("listens to the judges' channel of the game", () => {
      expect(cable.params).toEqual({ channel: "LiveProtocolChannel", game_id: 1 })
    })

  })

  describe("on a game nobody leads, with the server answering", () => {
    beforeEach(async () => {
      respond = () => json(200, { saved: [] })
      await mount()
      suspect(2)
      await flushPromises()
      await tick()
      press("KeyZ", { ctrlKey: true })
      await flushPromises()
      await tick()
    })

    it("sends its writer id with a delete", () => {
      expect(calls.filter((call) => call.method === "DELETE").map((call) => [call.url.startsWith("/events/"), call.body.writer_id])).toEqual([[true, MY_ID]])
    })
  })

  describe("on a page without a writer id yet", () => {
    beforeEach(async () => {
      window.localStorage.clear()
      await mount()
      suspect(2)
    })

    it("draws one and keeps it for the game", () => {
      expect(sent("/events")[0].body.writer_id).toBe(window.localStorage.getItem("live_protocol_writer_1"))
    })
  })

  describe("on a game this browser leads", () => {
    beforeEach(async () => {
      await mount({ writer: me })
    })

    it("writes", () => {
      suspect(2)

      expect(sent("/events")).toHaveLength(1)
    })

    it("shows no banner", () => {
      expect(banner()).toBeNull()
    })
  })

  describe("on a game MafHost leads", () => {
    beforeEach(async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "post", events: [{ client_id: "old", action_id: "old", kind: "note", phase: "day", day_number: 1, actor_seat: null, target_seats: [], text: "x", metadata: {} }] }]))
      await mount({ writer: mafhost })
    })

    it("shows who leads", () => {
      expect(banner().querySelector(".lp-writer-title").textContent).toBe("writer.read_only_api")
    })

    it("leaves the work panel out", () => {
      expect(document.querySelector("#lp-work")).toBeNull()
    })

    it("ignores the recording keys", () => {
      suspect(2)

      expect([controller.events.length, sent("/events")]).toEqual([events.length, []])
    })

    it("ignores a click on a seat", () => {
      click('[data-seat="5"]')

      expect([controller.events.length, controller.state.speaker, sent("/events")]).toEqual([events.length, 1, []])
    })

    it("ignores a message of another scope", async () => {
      cable.callbacks.received({ scope: "nominees" })
      await flushPromises()

      expect(sent("/journal")).toEqual([])
    })

    describe("when reading the journal fails", () => {
      beforeEach(async () => {
        respond = () => Promise.reject(new TypeError("offline"))
        cable.callbacks.received({ scope: "journal" })
        await flushPromises()
      })

      it("keeps what it shows", () => {
        expect([controller.events, banner() !== null]).toEqual([events, true])
      })
    })

    describe("when the server refuses to give the journal", () => {
      beforeEach(async () => {
        respond = () => json(404, { error: "not found" })
        cable.callbacks.received({ scope: "journal" })
        await flushPromises()
      })

      it("keeps what it shows", () => {
        expect([controller.events, document.querySelector("#lp-work")]).toEqual([events, null])
      })
    })

    it("still switches the side tabs", () => {
      click('[data-tab="sheet"]')

      expect(document.querySelector(".lp-sheet")).not.toBeNull()
    })

    it("keeps its old queue unsent and off the screen", () => {
      expect([sent("/events"), queued().length, controller.events.length]).toEqual([[], 1, events.length])
    })

    describe("when the journal changes", () => {
      beforeEach(async () => {
        respond = (url) => (url === "/journal" ? json(200, { players, events: deal, writer: mafhost }) : new Promise(() => {}))
        cable.callbacks.received({ scope: "journal" })
        await flushPromises()
      })

      it("reads it again and replays it", () => {
        expect([sent("/journal").map((call) => call.method), controller.events]).toEqual([["GET"], deal])
      })

      it("stays read-only", () => {
        expect(banner()).not.toBeNull()
      })
    })

    describe("when MafHost releases the game", () => {
      beforeEach(async () => {
        const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
        respond = (url) => (url === "/journal" ? json(200, { players, events, writer: released }) : new Promise(() => {}))
        cable.callbacks.received({ scope: "writer", writer: released })
        await flushPromises()
      })

      it("writes again", () => {
        expect([banner(), document.querySelector("#lp-work") !== null]).toEqual([null, true])
      })

      it("sends its old queue first, without a claim: it wrote last", () => {
        suspect(2)

        expect([calls.map((call) => call.url).filter((url) => url !== "/journal"), queued().some((item) => item.type === "claim")]).toEqual([["/events"], false])
      })
    })

    describe("when taking over", () => {
      beforeEach(() => {
        click("[data-writer='take_over']")
      })

      it("keeps the question open on other keys", () => {
        press("KeyS")

        expect(document.querySelector("[role='dialog']")).not.toBeNull()
      })

      it("asks first", () => {
        expect(document.querySelector("[role='dialog'] h2").textContent).toBe("writer.confirm_title")
      })

      it("sends nothing before the answer", () => {
        expect(sent("/writer")).toEqual([])
      })

      it("closes the question on cancel", () => {
        click("[data-writer='cancel']")

        expect([document.querySelector("[role='dialog']"), banner() !== null]).toEqual([null, true])
      })

      it("closes the question on Escape", () => {
        press("Escape")

        expect(document.querySelector("[role='dialog']")).toBeNull()
      })

      describe("and confirming", () => {
        beforeEach(async () => {
          respond = (url) => {
            if (url === "/writer") return json(200, { writer: { ...me, claimed_at: "2026-12-02T16:20:00.000Z" } })
            if (url === "/journal") return json(200, { players, events: deal, writer: { ...me, claimed_at: "2026-12-02T16:20:00.000Z" } })
            return new Promise(() => {})
          }
          controller.hint = "old hint"
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("takes the game over for this browser", () => {
          expect(sent("/writer").map((call) => [call.method, call.body])).toEqual([["POST", { writer_id: MY_ID, take_over: true }]])
        })

        it("sends it as JSON", () => {
          expect(sent("/writer")[0].headers).toMatchObject({ "Content-Type": "application/json", Accept: "application/json" })
        })

        it("reads the journal again and replays it", () => {
          expect(controller.events).toEqual(deal)
        })

        it("discards its unsent queue", () => {
          expect(queued()).toEqual([])
        })

        it("hides the banner and writes again", () => {
          expect([banner(), document.querySelector("#lp-work") !== null]).toEqual([null, true])
        })

        it("clears an old hint", () => {
          expect(document.querySelector(".lp-flash")).toBeNull()
        })

        it("lets the keys write", () => {
          ["Digit1", "Digit3", "Digit4", "Digit2", "Enter"].forEach((code) => press(code))

          expect(sent("/events")).toHaveLength(1)
        })
      })

      describe("and the take over fails", () => {
        beforeEach(async () => {
          respond = () => Promise.reject(new TypeError("offline"))
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("stays read-only and says so", () => {
          expect([banner() !== null, document.querySelector(".lp-flash").textContent]).toEqual([true, "connection.offline"])
        })

        it("closes the question", () => {
          expect(document.querySelector("[role='dialog']")).toBeNull()
        })

        it("keeps the queue", () => {
          expect(queued().length).toBe(1)
        })
      })

      describe("and the server refuses the take over", () => {
        beforeEach(async () => {
          respond = () => json(422)
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("stays read-only and says so", () => {
          expect([banner() !== null, document.querySelector(".lp-flash").textContent]).toEqual([true, "connection.rejected"])
        })
      })
    })
  })

  describe("when another writer took the game while this page wrote", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      respond = (url) => {
        if (url === "/events") return json(409, { writer: mafhost })
        if (url === "/journal") return json(200, { players, events, writer: mafhost })
        return new Promise(() => {})
      }
      suspect(2)
      suspect(3)
      await flushPromises()
      await tick()
    })

    it("alerts who took it", () => {
      expect(document.querySelector(".lp-writer--lost .lp-writer-title").textContent).toBe("writer.lost")
    })

    it("says the unsent actions are dropped", () => {
      expect(document.querySelector(".lp-writer--lost .lp-writer-hint")).not.toBeNull()
    })

    it("discards the queue", () => {
      expect([queued(), sent("/events").length]).toEqual([[], 1])
    })

    it("shows the server's journal without its own unsent actions", () => {
      expect(controller.events).toEqual(events)
    })

    it("stops writing", () => {
      suspect(4)

      expect(sent("/events").length).toBe(1)
    })

    it("offers to take it back", () => {
      expect(document.querySelector(".lp-writer--lost [data-writer='take_over']").textContent).toBe("writer.take_back")
    })

    it("does not show the refusal as a broken connection", () => {
      expect(document.querySelector(".lp-status--bad")).toBeNull()
    })

    it("stays read-only when the new writer releases the game", async () => {
      const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: released }) : new Promise(() => {}))
      cable.callbacks.received({ scope: "writer", writer: released })
      await flushPromises()

      expect([document.querySelector(".lp-writer--lost") !== null, document.querySelector("#lp-work")]).toEqual([true, null])
    })

    it("keeps the alert when the journal changes", async () => {
      cable.callbacks.received({ scope: "journal" })
      await flushPromises()

      expect(document.querySelector(".lp-writer--lost")).not.toBeNull()
    })

    describe("and taking it back", () => {
      beforeEach(async () => {
        respond = (url) => {
          if (url === "/writer") return json(200, { writer: me })
          if (url === "/journal") return json(200, { players, events, writer: me })
          return new Promise(() => {})
        }
        click("[data-writer='take_over']")
        click("[data-writer='confirm']")
        await flushPromises()
      })

      it("writes again without the alert", () => {
        expect([banner(), document.querySelector("#lp-work") !== null]).toEqual([null, true])
      })
    })
  })

  describe("when the channel says another writer took the game", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: mafhost }) : new Promise(() => {}))
      controller.hint = "old hint"
      cable.callbacks.received({ scope: "writer", writer: mafhost })
      await flushPromises()
    })

    it("clears an old hint", () => {
      expect(document.querySelector(".lp-flash")).toBeNull()
    })

    it("alerts without a dropped line for an empty queue", () => {
      expect([document.querySelector(".lp-writer--lost") !== null, document.querySelector(".lp-writer-hint")]).toEqual([true, null])
    })
  })

  describe("when the channel tells this page its own claim", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      cable.callbacks.received({ scope: "writer", writer: me })
      cable.callbacks.received({ scope: "journal" })
      await flushPromises()
    })

    it("keeps writing and reads nothing", () => {
      expect([banner(), sent("/journal")]).toEqual([null, []])
    })
  })

  describe("on a game another writer released", () => {
    beforeEach(async () => {
      await mount({ writer: { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" } })
      respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(200, { saved: [] }))
      suspect(2)
      await flushPromises()
      await tick()
    })

    it("claims it without a take over before the first write", () => {
      expect(calls.map((call) => [call.url, call.method, call.body.take_over])).toEqual([["/writer", "POST", false], ["/events", "POST", undefined]])
    })

    it("claims only once", async () => {
      suspect(3)
      await flushPromises()

      expect(sent("/writer")).toHaveLength(1)
    })
  })

  describe("on a game another writer released, undoing first", () => {
    beforeEach(async () => {
      await mount({ writer: { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" } })
      respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(200, {}))
      press("KeyZ", { ctrlKey: true })
      await flushPromises()
      await tick()
    })

    it("claims it before the delete", () => {
      expect(calls.map((call) => [call.url, call.method])).toEqual([["/writer", "POST"], ["/events/a1", "DELETE"]])
    })
  })

  describe("on a game MafHost leads, with nothing unsent, when it releases the game", () => {
    beforeEach(async () => {
      await mount({ writer: mafhost })
      const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: released }) : new Promise(() => {}))
      cable.callbacks.received({ scope: "writer", writer: released })
      await flushPromises()
      suspect(2)
    })

    it("claims it without a take over before the first write", () => {
      expect(calls.filter((call) => call.url !== "/journal").map((call) => [call.url, call.body.take_over])).toEqual([["/writer", false]])
    })
  })

  describe("when the server fails", () => {
    beforeEach(async () => {
      await mount()
      respond = () => json(500)
      suspect(2)
      await flushPromises()
      await tick()
    })

    it("retries later instead of giving up", () => {
      expect(document.querySelector(".lp-status--bad").textContent).toBe("connection.offline")
    })
  })

  describe("on a game another writer released, with unsent actions left", () => {
    beforeEach(async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "post", events: [{ client_id: "old", action_id: "old", kind: "note", phase: "day", day_number: 1, actor_seat: null, target_seats: [], text: "x", metadata: {} }] }]))
      await mount({ writer: { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" } })
    })

    it("sends them as they are, to learn from the server whether it lost the game", () => {
      expect(calls.map((call) => call.url)).toEqual(["/events"])
    })

    it("does not claim before its next action either", () => {
      suspect(2)

      expect(queued().some((item) => item.type === "claim")).toBe(false)
    })
  })

  describe("when the game is finished elsewhere", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      respond = () => json(409)
      suspect(2)
      await flushPromises()
      await tick()
    })

    it("shows the refusal and no writer alert", () => {
      expect([document.querySelector(".lp-status--bad").textContent, banner()]).toEqual(["connection.rejected", null])
    })
  })

  describe("on disconnect", () => {
    beforeEach(async () => {
      await mount()
      cable.unsubscribed = 0
      teardown(application)
      application = null
    })

    it("leaves the channel", () => {
      expect(cable.unsubscribed).toBe(1)
    })
  })

  describe("the time of the claim", () => {
    const writerTexts = { read_only_api: "%{time}", read_only_hint: "", take_over: "" }

    class TimedController extends LiveProtocolController {
      get textsValue() { return new Proxy(texts, { get: (target, name) => (name === "writer" ? writerTexts : target[name]) }) }
    }

    const mountTimed = async (hour12) => {
      document.documentElement.lang = "en-GB"
      document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
        data-live-protocol-players-value='${JSON.stringify(players)}'
        data-live-protocol-events-value='${JSON.stringify(events)}'
        data-live-protocol-game-id-value="1"
        data-live-protocol-events-url-value="/events"
        data-live-protocol-writer-value='${JSON.stringify(mafhost)}'
        data-live-protocol-hour12-value="${hour12}"></div>`
      application = Application.start()
      application.register("live-protocol", TimedController)
      await Promise.resolve()
    }

    afterEach(() => {
      document.documentElement.lang = ""
    })

    it("follows the page language on the 24-hour clock", async () => {
      await mountTimed(false)

      expect(banner().querySelector(".lp-writer-title").textContent).toMatch(/^\d{2}:00$/)
    })

    it("follows the user's 12-hour clock in the page language", async () => {
      await mountTimed(true)

      expect(banner().querySelector(".lp-writer-title").textContent).toMatch(/^\d{1,2}:00 pm$/)
    })
  })
})
