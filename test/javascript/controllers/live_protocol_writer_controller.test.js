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
// The groups are listed, unlike in the other tests: the controller copies the texts, and a bare Proxy copies as empty.
const TEXT_GROUPS = ["review", "filter", "summary", "sheet", "writer", "connection", "common", "strip", "roles", "deal", "speech", "vote", "night", "best", "leaving", "finish", "results", "out", "actions", "pending", "log", "errors"]
const texts = Object.fromEntries(TEXT_GROUPS.map((group) => [group, new Proxy({}, { get: (_target, name) => `${group}.${String(name)}` })]))
// The banner of a journal changed in another tab copies these texts.
const BANNER_TEXTS = ["lost", "take_back", "take_over", "taking_over", "confirm_title", "confirm_text", "cancel", "name_api", "name_web", "dropped_one", "dropped_other"]
texts.writer = new Proxy({}, {
  get: (_target, name) => (name === "here" ? { lost: "writer.here.lost" } : `writer.${String(name)}`),
  ownKeys: () => BANNER_TEXTS,
  getOwnPropertyDescriptor: () => ({ enumerable: true, configurable: true })
})
const actions = [{ type: "finish_deal", mode: "static", seats: [5], text: "план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
const journal = (list) => list.reduce((done, action, index) =>
  [...done, ...decide(replay(players, done), action).events.map((event) => ({ ...event, action_id: `a${index}` }))], [])
const events = journal(actions)
const deal = journal(actions.slice(0, 1))
// Finished on the live protocol, and one left on a speech: a game finished on the protocol form partway through.
const over = journal([...actions, { type: "suspect", seats: [4] }, { type: "foul", seats: [5] }, { type: "finish_game", result: "draw" }])
const partway = journal([...actions, { type: "suspect", seats: [4] }, { type: "foul", seats: [5] }, { type: "nominate", seats: [6] }])

const MY_ID = "my-browser"
const mafhost = { kind: "api_token", device: "Pixel", user: "Mr. Wolf", claimed_at: "2026-12-02T15:00:00.000Z" }
const MY_USER = 7
const me = { kind: "web", user: "Анна", claimed_at: "2026-12-02T14:00:00.000Z", web_id: MY_ID, user_id: MY_USER }
const queueKey = "live_protocol_queue_1"

class TestController extends LiveProtocolController {
  get textsValue() { return texts }
}

const json = (status, body) => Promise.resolve(new Response(body === undefined ? "" : JSON.stringify(body), { status }))
const flushPromises = async () => { for (let step = 0; step < 10; step += 1) await Promise.resolve() }
const tick = () => new Promise((resolve) => { setTimeout(resolve, 0) })
const deferred = () => {
  let resolve
  const promise = new Promise((done) => { resolve = done })
  return { promise, resolve }
}
const oldQueue = () => JSON.stringify([{ type: "post", events: [{ client_id: "old", action_id: "old", kind: "note", phase: "day", day_number: 1, actor_seat: null, target_seats: [], text: "x", metadata: {} }] }])

describe("LiveProtocolController and the writer of the game", () => {
  let application
  let controller
  let calls
  let respond

  const mount = async ({ writer = null, list = events, finished = false } = {}) => {
    document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
      data-live-protocol-players-value='${JSON.stringify(players)}'
      data-live-protocol-events-value='${JSON.stringify(list)}'
      data-live-protocol-game-id-value="1"
      data-live-protocol-user-id-value="${MY_USER}"
      data-live-protocol-events-url-value="/events"
      data-live-protocol-journal-url-value="/journal"
      data-live-protocol-writer-url-value="/writer"
      data-live-protocol-finished-value="${finished}"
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
  const work = () => document.querySelector("#lp-work")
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

  // A send waiting for its retry would otherwise go out during a later example.
  afterEach(() => {
    controller.queue.discard()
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

  describe("on a game this browser leads for another user", () => {
    beforeEach(async () => {
      await mount({ writer: { ...me, user_id: MY_USER + 1 } })
    })

    it("only shows the game", () => {
      expect([banner().querySelector(".lp-writer-title").textContent, document.querySelector("#lp-work")]).toEqual(["writer.read_only_web", null])
    })
  })

  describe("on a game MafHost leads", () => {
    beforeEach(async () => {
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

    describe("when the channel (re)subscribes", () => {
      beforeEach(async () => {
        respond = (url) => (url === "/journal" ? json(200, { players, events: deal, writer: mafhost }) : new Promise(() => {}))
        cable.callbacks.connected()
        await flushPromises()
      })

      it("reads the journal it may have missed", () => {
        expect([sent("/journal").length, controller.events]).toEqual([1, deal])
      })
    })

    describe("when journal answers come back out of order", () => {
      let older
      let newer

      beforeEach(async () => {
        older = deferred()
        newer = deferred()
        const answers = [older, newer]
        respond = (url) => (url === "/journal" ? answers.shift().promise : new Promise(() => {}))
        cable.callbacks.received({ scope: "journal" })
        cable.callbacks.received({ scope: "journal" })
        newer.resolve(new Response(JSON.stringify({ players, events: deal, writer: mafhost }), { status: 200 }))
        await flushPromises()
        older.resolve(new Response(JSON.stringify({ players, events, writer: { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" } }), { status: 200 }))
        await flushPromises()
      })

      it("keeps the latest journal", () => {
        expect(controller.events).toEqual(deal)
      })

      it("keeps the latest writer", () => {
        expect(banner()).not.toBeNull()
      })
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

    })

    describe("when the game finishes", () => {
      beforeEach(async () => {
        respond = (url) => (url === "/journal" ? json(200, { players, events: deal, writer: null, finished: true }) : new Promise(() => {}))
        cable.callbacks.received({ scope: "journal" })
        await flushPromises()
      })

      it("shows the final journal", () => {
        expect(controller.events).toEqual(deal)
      })

      it("says the game is finished and offers nothing to take over", () => {
        expect([banner().textContent.trim(), document.querySelector("[data-writer]")]).toEqual(["writer.take_over_finished", null])
      })

      it("stays read-only", () => {
        press("Enter")

        expect([document.querySelector("#lp-work"), controller.events, sent("/events")]).toEqual([null, deal, []])
      })

      describe("and its result is reset, with nobody leading", () => {
        beforeEach(async () => {
          const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
          respond = (url) => (url === "/journal" ? json(200, { players, events, writer: released, finished: false }) : new Promise(() => {}))
          cable.callbacks.connected()
          await flushPromises()
        })

        it("writes again", () => {
          expect([banner(), document.querySelector("#lp-work") !== null]).toEqual([null, true])
        })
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

        it("hides the banner and writes again", () => {
          expect([banner(), document.querySelector("#lp-work") !== null]).toEqual([null, true])
        })

        it("closes the question", () => {
          expect([document.querySelector("[role='dialog']"), controller.confirming, controller.taking]).toEqual([null, false, false])
        })

        it("clears an old hint", () => {
          expect(document.querySelector(".lp-flash")).toBeNull()
        })

        it("lets the keys write", () => {
          ["Digit1", "Digit3", "Digit4", "Digit2", "Enter"].forEach((code) => press(code))

          expect(sent("/events")).toHaveLength(1)
        })
      })

      describe("and confirming, with the channel's news of the take over arriving before the answer", () => {
        let answer

        beforeEach(async () => {
          answer = deferred()
          const claimed = { ...me, claimed_at: "2026-12-02T16:20:00.000Z" }
          respond = (url) => {
            if (url === "/writer") return answer.promise
            if (url === "/journal") return json(200, { players, events: [], writer: claimed })
            return new Promise(() => {})
          }
          click("[data-writer='confirm']")
          cable.callbacks.received({ scope: "writer", writer: claimed })
          await flushPromises()
          press("Enter")
          press("Digit1")
          answer.resolve(new Response(JSON.stringify({ writer: claimed }), { status: 200 }))
          await flushPromises()
        })

        it("keeps what the keys wrote meanwhile", () => {
          expect(controller.events.map((event) => event.kind)).toEqual(["deal"])
        })

        it("keeps the step the keys began", () => {
          expect(controller.ui.marks).toEqual([1])
        })

        it("reads the journal once", () => {
          expect(sent("/journal")).toHaveLength(1)
        })

        it("hides the banner and the question and writes", () => {
          expect([banner(), document.querySelector("[role='dialog']"), document.querySelector("#lp-work") !== null]).toEqual([null, null, true])
        })

      })

      describe("and confirming after a failed try, with the channel's news of the take over arriving before the answer", () => {
        let answer

        beforeEach(async () => {
          answer = deferred()
          const claimed = { ...me, claimed_at: "2026-12-02T16:20:00.000Z" }
          respond = (url) => {
            if (url === "/writer") return answer.promise
            if (url === "/journal") return json(200, { players, events: [], writer: claimed })
            return new Promise(() => {})
          }
          controller.hint = "old hint"
          click("[data-writer='confirm']")
          cable.callbacks.received({ scope: "writer", writer: claimed })
          await flushPromises()
          answer.resolve(new Response(JSON.stringify({ writer: claimed }), { status: 200 }))
          await flushPromises()
        })

        it("clears the old hint", () => {
          expect(document.querySelector(".lp-flash")).toBeNull()
        })
      })

      describe("and confirming, with another writer taking the game again before the answer", () => {
        let answer
        let journalWriter

        beforeEach(async () => {
          answer = deferred()
          const claimed = { ...me, claimed_at: "2026-12-02T16:20:00.000Z" }
          journalWriter = claimed
          respond = (url) => {
            if (url === "/writer") return answer.promise
            if (url === "/journal") return json(200, { players, events: [], writer: journalWriter })
            return new Promise(() => {})
          }
          click("[data-writer='confirm']")
          cable.callbacks.received({ scope: "writer", writer: claimed })
          await flushPromises()
          press("Enter")
          journalWriter = mafhost
          cable.callbacks.received({ scope: "writer", writer: mafhost })
          await flushPromises()
          answer.resolve(new Response(JSON.stringify({ writer: claimed }), { status: 200 }))
          await flushPromises()
        })

        it("keeps saying the game was lost and the unsent actions are dropped", () => {
          expect([document.querySelector(".lp-writer--lost") !== null, document.querySelector(".lp-writer--lost .lp-writer-hint") !== null]).toEqual([true, true])
        })

        it("stays read-only", () => {
          expect(document.querySelector("#lp-work")).toBeNull()
        })

        it("closes the question", () => {
          expect(document.querySelector("[role='dialog']")).toBeNull()
        })
      })

      describe("and confirming, with the channel's journal read still on its way when the answer comes", () => {
        let answer
        let older
        let newer

        beforeEach(async () => {
          answer = deferred()
          older = deferred()
          newer = deferred()
          const claimed = { ...me, claimed_at: "2026-12-02T16:20:00.000Z" }
          const answers = [older, newer]
          respond = (url) => {
            if (url === "/writer") return answer.promise
            if (url === "/journal") return answers.shift().promise
            return new Promise(() => {})
          }
          click("[data-writer='confirm']")
          cable.callbacks.received({ scope: "writer", writer: claimed })
          answer.resolve(new Response(JSON.stringify({ writer: claimed }), { status: 200 }))
          await flushPromises()
          newer.resolve(new Response(JSON.stringify({ players, events: deal, writer: claimed }), { status: 200 }))
          await flushPromises()
          older.resolve(new Response(JSON.stringify({ players, events, writer: mafhost }), { status: 200 }))
          await flushPromises()
        })

        it("reads the journal twice", () => {
          expect(sent("/journal")).toHaveLength(2)
        })

        it("keeps the newer journal and writes", () => {
          expect([controller.events, banner(), document.querySelector("#lp-work") !== null]).toEqual([deal, null, true])
        })
      })

      describe("and confirming, while the answers are on their way", () => {
        let answer
        let read
        const dialog = () => document.querySelector("[role='dialog']")
        const confirm = () => document.querySelector("[data-writer='confirm']")

        beforeEach(async () => {
          answer = deferred()
          read = deferred()
          respond = (url) => {
            if (url === "/writer") return answer.promise
            if (url === "/journal") return read.promise
            return new Promise(() => {})
          }
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("keeps the question open and busy", () => {
          expect([dialog().getAttribute("aria-busy"), confirm().textContent, confirm().disabled]).toEqual(["true", "writer.taking_over", true])
        })

        it("moves the focus into the dialog", () => {
          expect(document.activeElement).toBe(dialog())
        })

        it("sends the take over once on a second confirm", async () => {
          controller.writerAction("confirm")
          await flushPromises()

          expect(sent("/writer")).toHaveLength(1)
        })

        it("keeps the question open on Escape", () => {
          press("Escape")

          expect([dialog().getAttribute("aria-busy"), controller.confirming]).toEqual(["true", true])
        })

        it("keeps the question open on cancel", () => {
          controller.writerAction("cancel")

          expect([dialog().getAttribute("aria-busy"), controller.taking]).toEqual(["true", true])
        })

        it("stays busy after the take over until the journal is read", async () => {
          answer.resolve(new Response(JSON.stringify({ writer: me }), { status: 200 }))
          await flushPromises()

          expect([sent("/journal").length, dialog().getAttribute("aria-busy")]).toEqual([1, "true"])
        })

        it("stays busy when the journal changes meanwhile", async () => {
          cable.callbacks.received({ scope: "journal" })
          read.resolve(new Response(JSON.stringify({ players, events: deal, writer: mafhost }), { status: 200 }))
          await flushPromises()

          expect([controller.events, dialog().getAttribute("aria-busy"), document.activeElement]).toEqual([deal, "true", dialog()])
        })

        it("closes the question once the journal is read", async () => {
          answer.resolve(new Response(JSON.stringify({ writer: me }), { status: 200 }))
          await flushPromises()
          read.resolve(new Response(JSON.stringify({ players, events: deal, writer: me }), { status: 200 }))
          await flushPromises()

          expect([dialog(), banner(), document.querySelector("#lp-work") !== null]).toEqual([null, null, true])
        })
      })

      describe("and the take over fails", () => {
        beforeEach(async () => {
          respond = () => Promise.reject(new TypeError("offline"))
          controller.hint = "old hint"
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("stays read-only and says so in the question", () => {
          expect([banner() !== null, document.querySelector("[role='dialog'] [role='alert']").textContent]).toEqual([true, "writer.take_over_offline"])
        })

        it("is no longer busy and offers to try again with the focus on it", () => {
          expect([document.querySelector("[role='dialog']").hasAttribute("aria-busy"), document.querySelector("[data-writer='confirm']").disabled, document.activeElement])
            .toEqual([false, false, document.querySelector("[data-writer='confirm']")])
        })

        it("leaves the old hint alone", () => {
          expect(document.querySelector(".lp-flash").textContent).toBe("old hint")
        })

        it("closes the question and forgets the failure on Escape", () => {
          press("Escape")
          click("[data-writer='take_over']")

          expect([document.querySelectorAll("[role='dialog']").length, document.querySelector("[role='dialog'] [role='alert']")]).toEqual([1, null])
        })

        it("closes the question on cancel", () => {
          click("[data-writer='cancel']")

          expect([document.querySelector("[role='dialog']"), controller.takeOverError]).toEqual([null, null])
        })

        describe("and succeeds on the next try", () => {
          beforeEach(async () => {
            respond = (url) => {
              if (url === "/writer") return json(200, { writer: me })
              if (url === "/journal") return json(200, { players, events: deal, writer: me })
              return new Promise(() => {})
            }
            click("[data-writer='confirm']")
            await flushPromises()
          })

          it("writes without the question", () => {
            expect([document.querySelector("[role='dialog']"), document.querySelector("#lp-work") !== null]).toEqual([null, true])
          })
        })
      })

      describe("and confirming again while the failure is shown", () => {
        beforeEach(async () => {
          respond = () => Promise.reject(new TypeError("offline"))
          click("[data-writer='confirm']")
          await flushPromises()
          respond = () => new Promise(() => {})
          click("[data-writer='confirm']")
        })

        it("hides the failure while busy", () => {
          expect([document.querySelector("[role='alert']"), document.querySelector("[role='dialog']").getAttribute("aria-busy")]).toEqual([null, "true"])
        })
      })

      describe("and the game is finished", () => {
        beforeEach(async () => {
          respond = () => json(409)
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("says so in the question and offers only to cancel, with the focus on it", () => {
          expect([
            document.querySelector("[role='dialog'] [role='alert']").textContent,
            document.querySelector("[data-writer='confirm']"),
            document.activeElement
          ]).toEqual(["writer.take_over_finished", null, document.querySelector("[data-writer='cancel']")])
        })
      })

      describe("and the journal says the game finished while the question is open", () => {
        beforeEach(async () => {
          respond = (url) => (url === "/journal" ? json(200, { players, events, writer: null, finished: true }) : new Promise(() => {}))
          cable.callbacks.received({ scope: "journal" })
          await flushPromises()
        })

        it("closes the question and says the game is finished", () => {
          expect([document.querySelector("[role='dialog']"), banner().textContent.trim()]).toEqual([null, "writer.take_over_finished"])
        })
      })

      describe("and the journal says the game finished before the take over is refused", () => {
        beforeEach(async () => {
          const answer = deferred()
          respond = (url) => (url === "/writer" ? answer.promise : json(200, { players, events, writer: null, finished: true }))
          click("[data-writer='confirm']")
          cable.callbacks.received({ scope: "journal" })
          await flushPromises()
          answer.resolve(new Response("", { status: 409 }))
          await flushPromises()
        })

        it("does not bring the question back", () => {
          expect([document.querySelector("[role='dialog']"), banner().textContent.trim(), document.querySelector("#lp-work")])
            .toEqual([null, "writer.take_over_finished", null])
        })
      })

      describe("and the game finished right after the take over", () => {
        beforeEach(async () => {
          respond = (url) => (url === "/writer" ? json(200, { writer: null }) : json(200, { players, events, writer: null, finished: true }))
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("closes the question and stays read-only", () => {
          expect([document.querySelector("[role='dialog']"), banner().textContent.trim(), document.querySelector("#lp-work")])
            .toEqual([null, "writer.take_over_finished", null])
        })
      })

      describe("and the server refuses the take over", () => {
        beforeEach(async () => {
          respond = () => json(422)
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("stays read-only and says so in the question", () => {
          expect([banner() !== null, document.querySelector("[role='dialog'] [role='alert']").textContent]).toEqual([true, "writer.take_over_failed"])
        })
      })

      describe("and the server fails", () => {
        beforeEach(async () => {
          respond = () => json(500)
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("says the server refused", () => {
          expect(document.querySelector("[role='dialog'] [role='alert']").textContent).toBe("writer.take_over_failed")
        })
      })

      describe("and the journal cannot be read after the take over", () => {
        beforeEach(async () => {
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(500))
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("says the protocol did not load and stays read-only", () => {
          expect([document.querySelector("[role='dialog'] [role='alert']").textContent, document.querySelector("#lp-work")]).toEqual(["writer.take_over_unread", null])
        })

        it("offers to try again", () => {
          expect(document.querySelector("[data-writer='confirm']").disabled).toBe(false)
        })

        describe("and the next try reads it", () => {
          beforeEach(async () => {
            respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(200, { players, events: deal, writer: me }))
            click("[data-writer='confirm']")
            await flushPromises()
          })

          it("takes over again and writes", () => {
            expect([sent("/writer").length, sent("/journal").length, document.querySelector("[role='dialog']"), controller.events]).toEqual([2, 2, null, deal])
          })
        })
      })

      describe("and the journal read throws after the take over", () => {
        beforeEach(async () => {
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : Promise.reject(new TypeError("offline")))
          click("[data-writer='confirm']")
          await flushPromises()
        })

        it("says the protocol did not load", () => {
          expect(document.querySelector("[role='dialog'] [role='alert']").textContent).toBe("writer.take_over_unread")
        })
      })

      describe("and confirming, with a read for the channel overtaking the take over's own read", () => {
        let own

        beforeEach(async () => {
          own = deferred()
          const reads = [own, { promise: json(200, { players, events: deal, writer: mafhost }) }]
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : reads.shift().promise)
          click("[data-writer='confirm']")
          await flushPromises()
          cable.callbacks.received({ scope: "journal" })
          await flushPromises()
          own.resolve(new Response(JSON.stringify({ players, events, writer: me }), { status: 200 }))
          await flushPromises()
        })

        it("keeps the newer journal, closes the question and tells of no failure", () => {
          expect([controller.events, controller.takeOverError, document.querySelector("[role='dialog']"), banner() !== null]).toEqual([deal, null, null, true])
        })
      })

      describe("and confirming, with the channel's news of the take over arriving after the answer, while its own read is out", () => {
        let own
        let newer
        const dialog = () => document.querySelector("[role='dialog']")

        beforeEach(async () => {
          own = deferred()
          newer = deferred()
          const reads = [own, newer]
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : reads.shift().promise)
          click("[data-writer='confirm']")
          await flushPromises()
          cable.callbacks.received({ scope: "writer", writer: me })
          own.resolve(new Response(JSON.stringify({ players, events, writer: me }), { status: 200 }))
          await flushPromises()
        })

        it("stays busy until the newer read lands", () => {
          expect([dialog().getAttribute("aria-busy"), document.querySelector("#lp-work")]).toEqual(["true", null])
        })

        it("writes once the newer read lands", async () => {
          newer.resolve(new Response(JSON.stringify({ players, events: deal, writer: me }), { status: 200 }))
          await flushPromises()

          expect([dialog(), controller.events, document.querySelector("#lp-work") !== null]).toEqual([null, deal, true])
        })

        it("says the protocol did not load when the newer read fails", async () => {
          newer.resolve(new Response("", { status: 500 }))
          await flushPromises()

          expect(dialog().querySelector(".lp-dialog-error").textContent).toBe("writer.take_over_unread")
        })
      })

      describe("and confirming, with its own read failing while a newer read is out", () => {
        let newer

        beforeEach(async () => {
          const own = deferred()
          newer = deferred()
          const reads = [own, newer]
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : reads.shift().promise)
          click("[data-writer='confirm']")
          await flushPromises()
          cable.callbacks.received({ scope: "journal" })
          own.resolve(new Response("", { status: 500 }))
          await flushPromises()
        })

        it("waits for the newer read instead of failing", () => {
          expect([controller.takeOverError, document.querySelector("[role='dialog']").getAttribute("aria-busy")]).toEqual([null, "true"])
        })

        it("writes once the newer read lands", async () => {
          newer.resolve(new Response(JSON.stringify({ players, events: deal, writer: me }), { status: 200 }))
          await flushPromises()

          expect([document.querySelector("[role='dialog']"), document.querySelector("#lp-work") !== null]).toEqual([null, true])
        })
      })

      describe("and the page becomes the writer by the channel after a failure", () => {
        beforeEach(async () => {
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(500))
          click("[data-writer='confirm']")
          await flushPromises()
          respond = (url) => (url === "/journal" ? json(200, { players, events: deal, writer: me }) : new Promise(() => {}))
          cable.callbacks.received({ scope: "journal" })
          await flushPromises()
        })

        it("forgets the question", () => {
          expect([controller.confirming, controller.takeOverError, document.querySelector("#lp-work") !== null]).toEqual([false, null, true])
        })

        it("does not bring the question back when the game is lost again", async () => {
          respond = (url) => (url === "/journal" ? json(200, { players, events: deal, writer: mafhost }) : new Promise(() => {}))
          cable.callbacks.received({ scope: "writer", writer: mafhost })
          await flushPromises()

          expect([document.querySelector(".lp-writer--lost") !== null, document.querySelector("[role='dialog']")]).toEqual([true, null])
        })
      })

      describe("and the page becomes the writer by the channel while the question is open", () => {
        beforeEach(async () => {
          const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
          respond = (url) => (url === "/journal" ? json(200, { players, events, writer: released }) : new Promise(() => {}))
          cable.callbacks.received({ scope: "writer", writer: released })
          await flushPromises()
        })

        it("forgets the question", () => {
          expect([controller.confirming, document.querySelector("#lp-work") !== null]).toEqual([false, true])
        })
      })

      describe("and the journal changes while a failure is shown", () => {
        beforeEach(async () => {
          respond = () => Promise.reject(new TypeError("offline"))
          click("[data-writer='confirm']")
          await flushPromises()
          document.querySelector("[data-writer='cancel']").focus()
          respond = (url) => (url === "/journal" ? json(200, { players, events: deal, writer: mafhost }) : new Promise(() => {}))
          cable.callbacks.received({ scope: "journal" })
          await flushPromises()
        })

        it("keeps the focus where the judge put it", () => {
          expect([controller.events, document.activeElement]).toEqual([deal, document.querySelector("[data-writer='cancel']")])
        })

        it("still shows the failure without announcing it again", () => {
          const error = document.querySelector(".lp-dialog-error")

          expect([error.textContent, error.hasAttribute("role")]).toEqual(["writer.take_over_offline", false])
        })
      })

      describe("and the answers never come", () => {
        const hang = (_url, options) => new Promise((_resolve, reject) => {
          options.signal.addEventListener("abort", () => reject(new DOMException("aborted", "AbortError")))
        })

        beforeEach(() => {
          vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] })
        })

        afterEach(() => {
          vi.useRealTimers()
        })

        it("waits up to 20 seconds for the take over", async () => {
          respond = hang
          click("[data-writer='confirm']")
          await vi.advanceTimersByTimeAsync(19999)

          expect(document.querySelector("[role='dialog']").getAttribute("aria-busy")).toBe("true")
        })

        it("gives up on the take over after 20 seconds and offers to try again", async () => {
          respond = hang
          click("[data-writer='confirm']")
          await vi.advanceTimersByTimeAsync(20000)
          await flushPromises()

          expect([document.querySelector(".lp-dialog-error").textContent, document.querySelector("[data-writer='confirm']").disabled]).toEqual(["writer.take_over_offline", false])
        })

        it("gives up on the journal after 20 seconds in all", async () => {
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : new Promise(() => {}))
          click("[data-writer='confirm']")
          await vi.advanceTimersByTimeAsync(20000)
          await flushPromises()

          expect(document.querySelector(".lp-dialog-error").textContent).toBe("writer.take_over_unread")
        })

        it("leaves no timer behind once the take over is done", async () => {
          respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(200, { players, events: deal, writer: me }))
          click("[data-writer='confirm']")
          await flushPromises()

          expect([document.querySelector("#lp-work") !== null, vi.getTimerCount()]).toEqual([true, 0])
        })
      })

      describe("and confirming, with the channel's news of the take over arriving before a failed answer", () => {
        let answer

        beforeEach(async () => {
          answer = deferred()
          const claimed = { ...me, claimed_at: "2026-12-02T16:20:00.000Z" }
          respond = (url) => {
            if (url === "/writer") return answer.promise
            if (url === "/journal") return json(200, { players, events: [], writer: claimed })
            return new Promise(() => {})
          }
          click("[data-writer='confirm']")
          cable.callbacks.received({ scope: "writer", writer: claimed })
          await flushPromises()
          answer.resolve(new Response("", { status: 500 }))
          await flushPromises()
        })

        it("writes and forgets the question", () => {
          expect([controller.confirming, controller.taking, controller.takeOverError, document.querySelector("#lp-work") !== null]).toEqual([false, false, null, true])
        })
      })
    })
  })

  describe("on a game MafHost leads, with unsent actions left", () => {
    beforeEach(async () => {
      window.localStorage.setItem(queueKey, oldQueue())
      await mount({ writer: mafhost })
    })

    it("alerts that MafHost took the game and the actions are dropped", () => {
      expect([document.querySelector(".lp-writer--lost .lp-writer-title").textContent, document.querySelector(".lp-writer--lost .lp-writer-hint") !== null])
        .toEqual(["writer.lost", true])
    })

    it("discards the queue without sending it", () => {
      expect([queued(), sent("/events"), controller.events]).toEqual([[], [], events])
    })

    describe("when MafHost releases the game", () => {
      beforeEach(async () => {
        const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
        respond = (url) => (url === "/journal" ? json(200, { players, events, writer: released }) : new Promise(() => {}))
        cable.callbacks.received({ scope: "writer", writer: released })
        await flushPromises()
      })

      it("keeps the alert and stays read-only", () => {
        expect([document.querySelector(".lp-writer--lost") !== null, document.querySelector("#lp-work")]).toEqual([true, null])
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

    describe("and the game finishes", () => {
      beforeEach(async () => {
        respond = (url) => (url === "/journal" ? json(200, { players, events, writer: null, finished: true }) : new Promise(() => {}))
        cable.callbacks.received({ scope: "journal" })
        await flushPromises()
      })

      it("keeps the alert with the dropped actions and stays read-only", () => {
        expect([
          document.querySelector(".lp-writer--lost .lp-writer-title").textContent,
          document.querySelectorAll(".lp-writer--lost .lp-writer-hint").length,
          document.querySelector("#lp-work")
        ]).toEqual(["writer.lost", 2, null])
      })

      it("says the game is finished instead of offering to take it back", () => {
        expect([[...document.querySelectorAll(".lp-writer--lost .lp-writer-hint")].at(-1).textContent, document.querySelector("[data-writer]")])
          .toEqual(["writer.take_over_finished", null])
      })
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

      it("shows the connection as saved, not as the refusal", () => {
        expect([document.querySelector(".lp-status").textContent, document.querySelector(".lp-status--bad")]).toEqual(["connection.saved", null])
      })
    })

    describe("and taking it back, with the channel's news of it arriving before the answer", () => {
      let answer

      beforeEach(async () => {
        answer = deferred()
        respond = (url) => {
          if (url === "/writer") return answer.promise
          if (url === "/journal") return json(200, { players, events, writer: me })
          return new Promise(() => {})
        }
        click("[data-writer='take_over']")
        click("[data-writer='confirm']")
        cable.callbacks.received({ scope: "writer", writer: me })
        await flushPromises()
        answer.resolve(new Response(JSON.stringify({ writer: me }), { status: 200 }))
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

  describe("when another writer took the game while this page wrote, and the journal cannot be read", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      respond = (url) => (url === "/events" ? json(409, { writer: mafhost }) : Promise.reject(new TypeError("offline")))
      suspect(2)
      await flushPromises()
      await tick()
    })

    it("does not show the refusal as a broken connection", () => {
      expect([document.querySelector(".lp-writer--lost") !== null, document.querySelector(".lp-status--bad")]).toEqual([true, null])
    })
  })

  describe("when the server refuses a write for another reason, naming a writer", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      respond = () => json(422, { writer: mafhost })
      suspect(2)
      await flushPromises()
      await tick()
    })

    it("keeps writing: only a conflict means another writer", () => {
      expect([banner(), document.querySelector(".lp-status--bad").textContent]).toEqual([null, "connection.rejected"])
    })
  })

  describe("when the channel says another writer took the game while a write is on its way", () => {
    let pending

    beforeEach(async () => {
      await mount({ writer: me })
      pending = deferred()
      respond = (url) => {
        if (url === "/events") return pending.promise
        if (url === "/journal") return json(200, { players, events, writer: mafhost })
        return new Promise(() => {})
      }
      suspect(2)
      suspect(3)
      cable.callbacks.received({ scope: "writer", writer: mafhost })
      await flushPromises()
      pending.resolve(new Response(JSON.stringify({ writer: mafhost }), { status: 409 }))
      await flushPromises()
      await tick()
    })

    it("keeps saying the unsent actions are dropped", () => {
      expect(document.querySelector(".lp-writer--lost .lp-writer-hint")).not.toBeNull()
    })

    it("reads the journal once", () => {
      expect(sent("/journal")).toHaveLength(1)
    })
  })

  describe("when a writing page's channel (re)subscribes", () => {
    const resubscribe = async (answer) => {
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: me, ...answer }) : new Promise(() => {}))
      cable.callbacks.connected()
      await flushPromises()
    }

    beforeEach(async () => {
      await mount({ writer: me })
      suspect(2)
      press("KeyS")
    })

    it("keeps its own journal, ahead of the server's, and the keys pressed", async () => {
      const ahead = controller.events
      await resubscribe({ finished: false })

      expect([ahead.length, controller.events, controller.ui.pending.type, work() !== null]).toEqual([events.length + 1, ahead, "suspect", true])
    })

    it("stops writing when the game was finished meanwhile", async () => {
      controller.queue.discard()
      await resubscribe({ events: deal, writer: null, finished: true })

      expect([controller.events, banner().textContent.trim(), work()]).toEqual([deal, "writer.take_over_finished", null])
    })
  })

  describe("when another writer took the game while this page's channel was down", () => {
    const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
    const lost = () => document.querySelector(".lp-writer--lost") !== null
    const settle = async () => {
      await flushPromises()
      await tick()
    }
    const body = (writer, answer = {}) => new Response(JSON.stringify({ players, events: deal, writer, finished: false, ...answer }), { status: 200 })
    // Every read of the journal and every other request waits for its answer, in the order they were made.
    const hold = () => {
      const held = { reads: [], writes: [] }
      respond = (url) => {
        const answer = deferred()
        held[url === "/journal" ? "reads" : "writes"].push(answer)
        return answer.promise
      }
      return held
    }
    const resubscribe = async (writer, answer = {}) => {
      respond = (url) => (url === "/journal" ? Promise.resolve(body(writer, answer)) : new Promise(() => {}))
      cable.callbacks.connected()
      await settle()
    }

    describe("and still leads it", () => {
      beforeEach(async () => {
        await mount({ writer: me })
        press("KeyS")
        controller.hint = "old hint"
        vi.spyOn(controller, "render")
        await resubscribe(mafhost)
      })

      it("says so at once and shows the server's journal", () => {
        expect([lost(), work(), controller.events, controller.ui.pending, document.querySelector(".lp-flash")]).toEqual([true, null, deal, null, null])
      })

      it("has dropped nothing", () => {
        expect(document.querySelector(".lp-writer-hint")).toBeNull()
      })

      it("reads the journal and draws the page once", () => {
        expect([sent("/journal").length, controller.render.mock.calls.length]).toEqual([1, 1])
      })
    })

    describe("with unsent actions", () => {
      beforeEach(async () => {
        await mount({ writer: me })
        suspect(2)
        suspect(3)
        await resubscribe(mafhost)
      })

      it("drops them and says so", () => {
        expect([lost(), controller.lost.dropped, queued(), controller.events]).toEqual([true, 2, [], deal])
      })
    })

    describe("with an unsent finish behind an action the server already has", () => {
      beforeEach(async () => {
        window.location.hash = ""
        await mount({ writer: me })
        controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
        const held = hold()
        suspect(2)
        press("KeyD", { shiftKey: true })
        cable.callbacks.connected()
        held.reads[0].resolve(body(mafhost))
        await settle()
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        await settle()
      })

      afterEach(() => { window.location.hash = "" })

      it("does not open the protocol form once that action is answered", () => {
        expect([lost(), controller.lost.dropped, window.location.hash]).toEqual([true, 2, ""])
      })
    })

    describe("and released it since", () => {
      beforeEach(() => mount({ writer: me }))

      it("says so too: the server would refuse the next write", async () => {
        await resubscribe(released)

        expect([lost(), work()]).toEqual([true, null])
      })

      it("drops the unsent actions, which claim nothing", async () => {
        suspect(2)
        await resubscribe(released)

        expect([lost(), controller.lost.dropped, queued()]).toEqual([true, 1, []])
      })
    })

    describe("and the game is finished since", () => {
      beforeEach(async () => {
        await mount({ writer: me })
        suspect(2)
        respond = (url) => (url === "/journal" ? Promise.resolve(body(null, { finished: true })) : new Promise(() => {}))
        cable.callbacks.connected()
        await settle()
      })

      it("says the game is finished and keeps the unsent action for the server's answer", () => {
        expect([lost(), banner().textContent.trim(), queued().length]).toEqual([false, "writer.take_over_finished", 1])
      })
    })

    describe("on a game the page has yet to claim", () => {
      beforeEach(() => mount({ writer: released }))

      it("keeps writing while nobody leads", async () => {
        await resubscribe(released)

        expect([banner(), work() !== null]).toEqual([null, true])
      })

      it("loses it once another writer leads", async () => {
        await resubscribe(mafhost)

        expect(lost()).toBe(true)
      })

      it("keeps writing while nobody leads and its claim is refused for another reason", async () => {
        respond = () => json(422)
        suspect(2)
        await settle()
        await resubscribe(released, { events })

        expect([banner(), queued().map((item) => item.type)]).toEqual([null, ["claim", "post"]])
      })
    })

    describe("with the page's own claim overtaking the journal's answer", () => {
      let held

      beforeEach(async () => {
        await mount({ writer: released })
        held = hold()
        cable.callbacks.connected()
        suspect(2)
      })

      it("keeps the game when the claim is answered first", async () => {
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        await settle()
        held.reads[0].resolve(body(mafhost))
        await settle()
        held.reads[1].resolve(body(me, { events }))
        await settle()

        expect([banner(), queued().length, held.reads.length]).toEqual([null, 1, 2])
      })

      it("keeps the game when the channel tells of the claim first", async () => {
        cable.callbacks.received({ scope: "writer", writer: me })
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        held.reads[0].resolve(body(mafhost))
        await settle()

        expect([banner(), held.reads.length]).toEqual([null, 3])
      })

      it("waits for the answer to the claim when the journal comes first, and reads it again", async () => {
        held.reads[0].resolve(body(mafhost))
        await settle()
        const before = [banner(), queued().length]
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        await settle()
        held.reads[1].resolve(body(mafhost))
        await settle()

        expect([before, lost()]).toEqual([[null, 2], true])
      })

      it("loses the game when the claim is refused", async () => {
        held.reads[0].resolve(body(mafhost))
        await settle()
        held.writes[0].resolve(new Response(JSON.stringify({ writer: mafhost }), { status: 409 }))
        await settle()

        expect([lost(), controller.lost.dropped]).toEqual([true, 1])
      })
    })

    describe("with the page's own claim on its way getting no answer", () => {
      let held
      let pause

      beforeEach(async () => {
        window.location.hash = ""
        await mount({ writer: released })
        controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
        pause = deferred()
        controller.queue.sleep = () => pause.promise
        held = hold()
        cable.callbacks.connected()
        suspect(2)
      })

      afterEach(() => { window.location.hash = "" })

      const undo = () => press("KeyZ", { ctrlKey: true })
      const failClaim = async () => {
        held.writes[0].resolve(new Response("", { status: 500 }))
        await settle()
      }
      const answerRead = async (index, writer) => {
        held.reads[index].resolve(body(writer, { events }))
        await settle()
      }
      const endPause = async () => {
        pause.resolve()
        await settle()
      }

      it("tells of the loss when the claim, undone, fails after the journal's answer", async () => {
        undo()
        await answerRead(0, mafhost)
        await failClaim()
        await endPause()
        await answerRead(1, mafhost)

        expect([lost(), work(), held.writes.length, held.reads.length]).toEqual([true, null, 1, 2])
      })

      it("tells of the loss when the claim, undone, had failed before the journal's answer", async () => {
        undo()
        await failClaim()
        await answerRead(0, mafhost)
        await endPause()
        await answerRead(1, mafhost)

        expect([lost(), held.writes.length, held.reads.length]).toEqual([true, 1, 2])
      })

      it("keeps writing when nobody leads, and reads the journal no more", async () => {
        undo()
        await answerRead(0, released)
        await failClaim()
        await endPause()
        await answerRead(1, released)

        expect([banner(), work() !== null, held.reads.length]).toEqual([null, true, 2])
      })

      it("tells of the loss when the claim is refused for another reason", async () => {
        await answerRead(0, mafhost)
        held.writes[0].resolve(new Response("{}", { status: 422 }))
        await settle()
        await answerRead(1, mafhost)

        expect([lost(), controller.lost.dropped, held.reads.length]).toEqual([true, 1, 2])
      })

      it("opens the protocol form after its own finish, with one more read for the claim", async () => {
        press("KeyD", { shiftKey: true })
        await answerRead(0, released)
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        await settle()
        await answerRead(1, me)
        for (const index of [1, 2]) {
          held.writes[index].resolve(new Response("{}", { status: 200 }))
          await settle()
        }

        expect([window.location.hash, held.writes.length, held.reads.length]).toEqual(["#form", 3, 2])
      })
    })

    describe("and the channel tells of its release before the journal's answer", () => {
      let held

      beforeEach(async () => {
        await mount({ writer: me })
        held = hold()
        cable.callbacks.connected()
        cable.callbacks.received({ scope: "writer", writer: released })
        await settle()
      })

      it("reads the journal again", () => {
        expect(held.reads).toHaveLength(2)
      })
    })

    describe("and wrote to the journal of a game that is free or this browser's again", () => {
      const moved = [...events, { ...events[0], client_id: "theirs", action_id: "theirs" }]
      const releasedAgain = { ...released, claimed_at: "2026-12-02T17:00:00.000Z", released_at: "2026-12-02T18:00:00.000Z" }
      const mineAgain = { ...me, claimed_at: "2026-12-02T18:00:00.000Z" }
      const reconnect = (writer, list = moved) => resubscribe(writer, { events: list })

      it("shows the journal of a game to claim before the next write, which still claims it", async () => {
        await mount({ writer: released })
        press("KeyS")
        controller.hint = "old hint"
        await reconnect(releasedAgain)
        const seen = [controller.events, banner(), controller.ui.pending, document.querySelector(".lp-flash")]
        suspect(2)

        expect([seen, queued().map((item) => item.type)]).toEqual([[moved, null, null, null], ["claim", "post"]])
      })

      it("drops what waits for a claim and names the writer", async () => {
        await mount({ writer: released })
        respond = () => json(422)
        suspect(2)
        await settle()
        await reconnect(releasedAgain)

        expect([lost(), controller.lost, queued(), controller.events]).toEqual([true, { writer: releasedAgain, dropped: 1, here: false }, [], moved])
      })

      it("keeps the tab open and shows the journal another tab took the game back to write", async () => {
        await mount({ writer: me })
        press("Digit2")
        click("[data-tab='sheet']")
        await reconnect(mineAgain)

        expect([controller.events, banner(), work() !== null, controller.ui.tab]).toEqual([moved, null, true, "sheet"])
      })

      it("drops what was not sent when another tab took the game back", async () => {
        await mount({ writer: me })
        suspect(2)
        await reconnect(mineAgain)

        expect([lost(), controller.lost, queued(), controller.events]).toEqual([true, { writer: mineAgain, dropped: 1, here: true }, [], moved])
        expect(document.querySelector(".lp-writer-title").textContent).toBe("writer.here.lost")
      })

      it("counts only what the journal shown lacks", async () => {
        await mount({ writer: me })
        suspect(2)
        suspect(3)
        press("KeyZ", { ctrlKey: true })
        suspect(4)
        const saved = controller.events.at(-2)
        controller.queue.items.push({ type: "delete", actionId: "gone" })
        await reconnect(mineAgain, [...moved, saved])

        expect(controller.lost.dropped).toBe(1)
      })

      it("counts a deletion the journal shown does not have yet", async () => {
        await mount({ writer: me })
        press("KeyZ", { ctrlKey: true })
        await reconnect(mineAgain)

        expect(controller.lost.dropped).toBe(1)
      })

      it("goes on writing when the journal has all it was sending", async () => {
        await mount({ writer: me })
        suspect(2)
        const shown = [...moved, controller.events.at(-1)]
        await reconnect(mineAgain, shown)

        expect([lost(), work() !== null, queued(), controller.events]).toEqual([false, true, [], shown])
      })

      it("shows the journal without an action another writer deleted", async () => {
        await mount({ writer: me })
        await reconnect(mineAgain, deal)

        expect([controller.events, banner()]).toEqual([deal, null])
      })

      it("shows the journal where another writer replaced the last action", async () => {
        const replaced = [deal[0], moved.at(-1)]
        await mount({ writer: me })
        await reconnect(mineAgain, replaced)

        expect(controller.events).toEqual(replaced)
      })

      it("keeps its own unsent actions on a journal that has not changed", async () => {
        await mount({ writer: me })
        suspect(2)
        press("KeyZ", { ctrlKey: true })
        suspect(3)
        const mine = controller.events
        await reconnect(me, events)

        expect([banner(), controller.events, queued().length]).toEqual([null, mine, 3])
      })

      it("claims by the claim last heard of when nothing was written since", async () => {
        await mount({ writer: released })
        await reconnect(releasedAgain, events)
        suspect(2)

        expect(sent("/writer").map((call) => call.body.last_claimed_at)).toEqual([releasedAgain.claimed_at])
      })

      it("claims by the claim it knew while the answer to its claim is not in", async () => {
        await mount({ writer: released })
        const held = hold()
        cable.callbacks.connected()
        suspect(2)
        held.reads[0].resolve(body(releasedAgain, { events: moved }))
        await settle()

        expect([controller.writer, queued().length, banner()]).toEqual([released, 2, null])
      })

      it("drops what was not sent when the claim is refused for a claim it missed", async () => {
        await mount({ writer: released })
        respond = (url) => (url === "/journal" ? Promise.resolve(body(releasedAgain, { events: moved })) : json(409, { writer: releasedAgain }))
        suspect(2)
        await settle()

        expect([sent("/writer").map((call) => call.body.last_claimed_at), sent("/events"), lost(), controller.lost.dropped, controller.events])
          .toEqual([[released.claimed_at], [], true, 1, moved])
      })
    })

    describe("and a write failed for want of a connection", () => {
      const moved = [...events, { ...events[0], client_id: "theirs", action_id: "theirs" }]

      beforeEach(() => vi.useFakeTimers())
      afterEach(() => vi.useRealTimers())

      const fail = async () => {
        await mount({ writer: me })
        respond = () => Promise.reject(new TypeError("offline"))
        suspect(2)
        await vi.advanceTimersByTimeAsync(999)
      }

      it("reads the journal before the write is repeated, and drops it on a journal that moved on", async () => {
        await fail()
        respond = (url) => (url === "/journal" ? Promise.resolve(body(me, { events: moved })) : json(200, { saved: [] }))
        await vi.advanceTimersByTimeAsync(1)

        expect([sent("/events").length, lost(), controller.events, queued()]).toEqual([1, true, moved, []])
      })

      it("repeats the write on the journal it knows", async () => {
        await fail()
        respond = (url) => (url === "/journal" ? Promise.resolve(body(me, { events })) : json(200, { saved: [] }))
        await vi.advanceTimersByTimeAsync(1)

        expect([sent("/events").length, lost(), queued(), controller.events.length]).toEqual([2, false, [], events.length + 1])
      })

      it("keeps the write back until the journal is read", async () => {
        await fail()
        let answer = () => json(503)
        respond = (url) => (url === "/journal" ? answer() : json(200, { saved: [] }))
        await vi.advanceTimersByTimeAsync(1)
        const unread = [sent("/journal").length, sent("/events").length, controller.connection]
        answer = () => Promise.resolve(body(me, { events: moved }))
        await vi.advanceTimersByTimeAsync(2000)

        expect([unread, sent("/journal").length, sent("/events").length, lost()]).toEqual([[1, 1, "offline"], 2, 1, true])
      })

      it("leaves it to the server when the journal is refused", async () => {
        await fail()
        respond = (url) => (url === "/journal" ? json(401) : json(401))
        await vi.advanceTimersByTimeAsync(1)

        expect([sent("/journal").length, sent("/events").length, controller.connection]).toEqual([1, 2, "rejected"])
      })

      it("stops reading once nothing is left to send, and sends nothing", async () => {
        await mount({ writer: me })
        respond = () => json(503)
        cable.callbacks.connected()
        suspect(2)
        await vi.advanceTimersByTimeAsync(0)
        cable.callbacks.disconnected()
        press("KeyZ", { ctrlKey: true })
        const before = calls.length
        await vi.advanceTimersByTimeAsync(60000)

        expect([calls.length - before, sent("/events"), queued()]).toEqual([0, [], []])
      })

      it("stops when the game is lost during the pause, with the journal unread", async () => {
        await fail()
        cable.callbacks.received({ scope: "writer", writer: mafhost })
        await vi.advanceTimersByTimeAsync(60000)

        expect([lost(), sent("/journal").length, sent("/events").length, controller.connection]).toEqual([true, 1, 1, "saved"])
      })

      it("leaves the journal alone once the page is left", async () => {
        await fail()
        controller.disconnect()
        await vi.advanceTimersByTimeAsync(1)

        expect([sent("/journal").length, sent("/events").length]).toEqual([0, 2])
      })
    })

    describe("and the page writes before it has read the journal", () => {
      const moved = [...events, { ...events[0], client_id: "theirs", action_id: "theirs" }]
      let held

      const answerRead = async (writer, list = events) => {
        held.reads.at(-1).resolve(body(writer, { events: list }))
        await settle()
      }
      const open = async (writer = me) => {
        await mount({ writer })
        held = hold()
      }
      const opened = async (writer) => {
        await open(writer)
        cable.callbacks.connected()
        await answerRead(writer ?? me)
        held.reads.length = 0
      }

      it("shows the action at once and sends it after the journal is read", async () => {
        await opened()
        cable.callbacks.connected()
        suspect(2)
        const before = [controller.events.length, held.writes.length, controller.connection]
        await answerRead(me)

        expect([before, held.reads.length, held.writes.length]).toEqual([[events.length + 1, 0, "saving"], 1, 1])
      })

      it("sends nothing on a journal that moved on", async () => {
        await opened()
        cable.callbacks.connected()
        suspect(2)
        await answerRead(me, moved)

        expect([held.writes, lost(), controller.events, queued()]).toEqual([[], true, moved, []])
      })

      it("reads the journal once for the actions made while the channel is down, and again for a later one", async () => {
        await opened()
        cable.callbacks.disconnected()
        suspect(2)
        suspect(3)
        await answerRead(me)
        for (const index of [0, 1]) {
          held.writes[index].resolve(new Response("{}", { status: 200 }))
          await settle()
        }
        const first = [held.reads.length, held.writes.length]
        suspect(4)

        expect([first, held.reads.length, held.writes.length]).toEqual([[1, 2], 2, 2])
      })

      it("reads it when the channel is silent though not yet reported down", async () => {
        await opened()
        let stale = false
        controller.subscription.consumer = { connection: { monitor: { connectionIsStale: () => stale } } }
        suspect(2)
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        await settle()
        const live = [held.reads.length, held.writes.length]
        stale = true
        press("KeyZ", { ctrlKey: true })

        expect([live, held.reads.length, held.writes.length]).toEqual([[0, 1], 1, 1])
      })

      it("sends at once on a page whose channel never connected", async () => {
        await open()
        controller.subscription.consumer = { connection: { monitor: { connectionIsStale: () => true } } }
        suspect(2)

        expect([held.reads.length, held.writes.length]).toEqual([0, 1])
      })

      it("waits for the newer read when a subscription comes meanwhile", async () => {
        await opened()
        cable.callbacks.connected()
        suspect(2)
        cable.callbacks.connected()
        held.reads[0].resolve(body(me, { events }))
        await settle()
        const before = held.writes.length
        await answerRead(me)

        expect([before, held.reads.length, held.writes.length]).toEqual([0, 2, 1])
      })

      it("sends nothing of an action undone while it waits", async () => {
        await opened()
        cable.callbacks.connected()
        suspect(2)
        press("KeyZ", { ctrlKey: true })
        await answerRead(me)

        expect([held.writes, queued(), controller.connection, controller.events]).toEqual([[], [], "saved", events])
      })

      it("claims at once, as the server checks the claim, and reads the journal before the write after it", async () => {
        await opened(released)
        cable.callbacks.connected()
        suspect(2)
        await answerRead(released)
        held.writes[0].resolve(new Response("{}", { status: 200 }))
        await settle()
        const before = [held.reads.length, held.writes.length]
        await answerRead(me, moved)

        expect([before, held.writes.length, lost()]).toEqual([[2, 1], 1, true])
      })

      it("says there is no connection while the read fails", async () => {
        await opened()
        cable.callbacks.connected()
        suspect(2)
        held.reads[0].resolve(new Response("", { status: 503 }))
        await settle()

        expect([controller.connection, held.writes.length]).toEqual(["offline", 0])
      })

      it("gives up a read that gets no answer", async () => {
        const limit = vi.spyOn(AbortSignal, "timeout")
        await open()
        cable.callbacks.connected()

        expect([limit.mock.calls, fetch.mock.calls.at(-1)[1].signal]).toEqual([[[20000]], limit.mock.results[0].value])
      })
    })

    describe("and the journal cannot be read", () => {
      const reads = () => sent("/journal").length
      const fail = async (answer) => {
        respond = (url) => (url === "/journal" ? answer() : new Promise(() => {}))
        cable.callbacks.connected()
        await vi.advanceTimersByTimeAsync(0)
      }
      const offline = () => Promise.reject(new TypeError("offline"))

      beforeEach(() => vi.useFakeTimers())
      afterEach(() => vi.useRealTimers())

      it("reads it again after a while, until it is told of the loss", async () => {
        await mount({ writer: me })
        await fail(offline)
        await vi.advanceTimersByTimeAsync(1999)
        const early = reads()
        await vi.advanceTimersByTimeAsync(1)
        const second = reads()
        respond = () => Promise.resolve(body(mafhost))
        await vi.advanceTimersByTimeAsync(2000)
        const told = [lost(), reads()]
        await vi.advanceTimersByTimeAsync(20000)

        expect([early, second, told, reads()]).toEqual([1, 2, [true, 3], 3])
      })

      it("reads it again after a server error", async () => {
        await mount({ writer: me })
        await fail(() => json(500))
        await vi.advanceTimersByTimeAsync(2000)

        expect(reads()).toBe(2)
      })

      it("does not repeat a read the server refused", async () => {
        await mount({ writer: me })
        await fail(() => json(404))
        await vi.advanceTimersByTimeAsync(20000)

        expect(reads()).toBe(1)
      })

      it("reads it again on a page that only shows the game, until it is answered", async () => {
        await mount({ writer: mafhost })
        respond = offline
        cable.callbacks.connected()
        cable.callbacks.received({ scope: "journal" })
        await vi.advanceTimersByTimeAsync(4000)
        const failed = [reads(), controller.events]
        respond = () => json(200, { players, events: deal, writer: mafhost })
        await vi.advanceTimersByTimeAsync(20000)

        expect([failed, reads(), controller.events]).toEqual([[4, events], 5, deal])
      })

      it("does not repeat a read the server refused to a page that only shows the game", async () => {
        await mount({ writer: mafhost })
        await fail(() => json(403))
        await vi.advanceTimersByTimeAsync(20000)

        expect(reads()).toBe(1)
      })

      it("keeps the player chosen in the review of a finished game", async () => {
        await mount({ list: partway, finished: true })
        await fail(offline)
        press("Digit4")
        respond = () => json(200, { players, events: over, writer: null, finished: true })
        await vi.advanceTimersByTimeAsync(2000)

        expect([controller.events, controller.ui.filter]).toEqual([over, 4])
      })

      it("keeps the question of a take over and its focus", async () => {
        await mount({ writer: mafhost })
        await fail(offline)
        click("[data-writer='take_over']")
        document.querySelector("[data-writer='confirm']").focus()
        respond = () => json(200, { players, events: deal, writer: mafhost })
        await vi.advanceTimersByTimeAsync(2000)

        expect([controller.events, document.activeElement.dataset.writer]).toEqual([deal, "confirm"])
      })

      it("keeps a take over on its way busy, and writes once it is answered", async () => {
        const answer = deferred()
        await mount({ writer: mafhost })
        await fail(offline)
        click("[data-writer='take_over']")
        respond = (url) => (url === "/writer" ? answer.promise : json(200, { players, events: deal, writer: mafhost }))
        click("[data-writer='confirm']")
        await vi.advanceTimersByTimeAsync(2000)
        const during = [controller.events, document.querySelector("[role='dialog']").getAttribute("aria-busy")]
        respond = () => json(200, { players, events, writer: me })
        answer.resolve(new Response(JSON.stringify({ writer: me }), { status: 200 }))
        await vi.advanceTimersByTimeAsync(20000)

        expect([during, document.querySelector("[role='dialog']"), work() !== null, reads()]).toEqual([[deal, "true"], null, true, 3])
      })

      it("writes after a take over whose own read failed", async () => {
        await mount({ writer: mafhost })
        cable.callbacks.connected()
        click("[data-writer='take_over']")
        respond = (url) => (url === "/writer" ? json(200, { writer: me }) : json(500))
        click("[data-writer='confirm']")
        await vi.advanceTimersByTimeAsync(0)
        const { takeOverError } = controller
        respond = () => json(200, { players, events: deal, writer: me })
        await vi.advanceTimersByTimeAsync(2000)

        expect([takeOverError, document.querySelector("[role='dialog']"), work() !== null, controller.events]).toEqual(["unread", null, true, deal])
      })

      it("keeps one repetition when another read fails meanwhile", async () => {
        await mount({ writer: me })
        await fail(offline)
        await vi.advanceTimersByTimeAsync(1000)
        cable.callbacks.connected()
        await vi.advanceTimersByTimeAsync(2000)

        expect(reads()).toBe(3)
      })

      it("shows the journal of a lost game once it is answered, and still tells of the loss and the dropped actions", async () => {
        await mount({ writer: me })
        await fail(offline)
        suspect(2)
        cable.callbacks.received({ scope: "writer", writer: mafhost })
        await vi.advanceTimersByTimeAsync(0)
        const alert = banner().outerHTML
        respond = () => json(200, { players, events: deal, writer: mafhost })
        await vi.advanceTimersByTimeAsync(20000)

        expect([lost(), controller.lost.dropped, banner().outerHTML, controller.events, reads()]).toEqual([true, 1, alert, deal, 4])
      })

      it("stops while the channel is down: the next subscription reads it", async () => {
        await mount({ writer: me })
        await fail(offline)
        cable.callbacks.disconnected()
        await vi.advanceTimersByTimeAsync(20000)

        expect(reads()).toBe(1)
      })

      it("stops once the page is left, even with the read still on its way", async () => {
        await mount({ writer: me })
        const answer = deferred()
        await fail(() => answer.promise)
        controller.disconnect()
        answer.resolve(new Response("", { status: 503 }))
        await vi.advanceTimersByTimeAsync(20000)

        expect(reads()).toBe(1)
      })
    })
  })

  describe("when the channel tells this page its own claim", () => {
    beforeEach(async () => {
      await mount({ writer: me })
      cable.callbacks.received({ scope: "writer", writer: me })
      cable.callbacks.received({ scope: "journal", finished: false })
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

  describe("on a game another writer released, with the only action behind the claim gone", () => {
    const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
    const settle = async () => {
      await flushPromises()
      await tick()
    }
    const undo = () => press("KeyZ", { ctrlKey: true })
    const finish = () => press("KeyD", { shiftKey: true })
    const writes = () => calls.filter((call) => call.url !== "/journal").map((call) => call.url)
    const saving = () => json(200, {})

    afterEach(() => { window.location.hash = "" })

    describe("undone after the claim was refused", () => {
      beforeEach(async () => {
        await mount({ writer: released })
        respond = () => json(422)
        suspect(2)
        await settle()
        undo()
        await settle()
      })

      it("leaves nothing to send", () => {
        expect([queued(), writes(), controller.connection]).toEqual([[], ["/writer"], "saved"])
      })

      it("claims the game again before the next write", async () => {
        respond = saving
        suspect(3)
        await settle()

        expect(writes()).toEqual(["/writer", "/writer", "/events"])
      })
    })

    it("does not claim again when the claim on its way went through", async () => {
      const claiming = deferred()
      await mount({ writer: released })
      respond = () => claiming.promise
      suspect(2)
      undo()
      claiming.resolve(new Response("{}", { status: 200 }))
      await settle()
      respond = saving
      suspect(3)
      await settle()

      expect(writes()).toEqual(["/writer", "/events"])
    })

    it("stays on the page when the action was a finish", async () => {
      const claiming = deferred()
      window.location.hash = ""
      await mount({ writer: released })
      controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
      respond = () => claiming.promise
      finish()
      undo()
      claiming.resolve(new Response("{}", { status: 200 }))
      await settle()

      expect([queued(), controller.connection, window.location.hash]).toEqual([[], "saved", ""])
    })

    it("claims before the next write when the claim came from an earlier visit", async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "claim" }, ...JSON.parse(oldQueue())]))
      respond = () => json(422)
      await mount({ writer: released })
      await settle()
      undo()
      await settle()
      respond = saving
      suspect(3)
      await settle()

      expect([writes(), queued()]).toEqual([["/writer", "/writer", "/events"], []])
    })

    describe("a finish the finished game refused", () => {
      beforeEach(async () => {
        window.location.hash = ""
        await mount({ writer: released })
        controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
        respond = (url) => (url === "/journal" ? new Promise(() => {}) : json(409))
        finish()
        await settle()
      })

      it("leaves nothing to send and stays on the page", () => {
        expect([queued(), writes(), controller.connection, window.location.hash]).toEqual([[], ["/writer"], "rejected", ""])
      })

      it("claims the game again before the next write, once the result is reset", async () => {
        respond = (url) => json(200, url === "/journal" ? { players, events, writer: released, finished: false } : {})
        cable.callbacks.received({ scope: "journal", finished: false })
        await settle()
        suspect(3)
        await settle()

        expect(writes()).toEqual(["/writer", "/writer", "/events"])
      })
    })
  })

  describe("on a finished game, with a claim left alone by an earlier visit", () => {
    beforeEach(async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "claim" }]))
      respond = () => json(409)
      await mount({ list: partway, finished: true })
      await flushPromises()
      await tick()
    })

    it("sends nothing and shows no refusal", () => {
      expect([calls, document.querySelector(".lp-status").textContent]).toEqual([[], "connection.saved"])
    })
  })

  describe("on a finished game, which names no writer, with a claim and an action left by an earlier visit", () => {
    beforeEach(async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "claim" }, ...JSON.parse(oldQueue())]))
      respond = () => json(409)
      await mount({ list: partway, finished: true })
      await flushPromises()
      await tick()
    })

    it("sends the claim and is refused", () => {
      expect([sent("/writer").length, controller.connection]).toEqual([1, "rejected"])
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
      window.localStorage.setItem(queueKey, oldQueue())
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
    const finished = { players, events, writer: null, finished: true }
    const reset = { players, events, writer: me, finished: false }
    const status = () => document.querySelector(".lp-status")
    const settle = async () => {
      await flushPromises()
      await tick()
    }
    const answer = (journalBody, write) => { respond = (url) => (url === "/journal" ? json(200, journalBody) : write()) }
    const signal = async (isFinished) => {
      cable.callbacks.received({ scope: "journal", finished: isFinished })
      await settle()
    }

    beforeEach(() => mount({ writer: me }))

    describe("and the journal cannot be read after the refusal", () => {
      beforeEach(async () => {
        respond = () => json(409)
        suspect(2)
        await settle()
      })

      it("shows the refusal and no writer alert", () => {
        expect([document.querySelector(".lp-status--bad").textContent, banner()]).toEqual(["connection.rejected_finished", null])
      })
    })

    describe("and the channel says so", () => {
      beforeEach(async () => {
        click('[data-tab="sheet"]')
        press("KeyS")
        controller.hint = "old hint"
        answer(finished, () => json(409))
        await signal(true)
      })

      it("shows the finished game with nothing to write or take over", () => {
        suspect(2)

        expect([banner().textContent.trim(), document.querySelector("[data-writer]"), work(), status().textContent, sent("/events")])
          .toEqual(["writer.take_over_finished", null, null, "", []])
      })

      it("drops the half-typed move and the hint and keeps the open tab", () => {
        expect([controller.ui.pending, document.querySelector(".lp-flash"), document.querySelector(".lp-sheet") !== null]).toEqual([null, null, true])
      })

      it("writes again once the result is reset", async () => {
        answer(reset, () => json(200, { saved: [] }))
        await signal(false)
        suspect(2)
        await settle()

        expect([banner(), controller.events.at(-1).kind, sent("/events").length, status().textContent]).toEqual([null, "suspect", 1, "connection.saved"])
      })
    })

    describe("and the channel says so while an action is on its way", () => {
      let write

      beforeEach(async () => {
        write = deferred()
        answer(finished, () => write.promise)
        suspect(2)
        await signal(true)
      })

      it("keeps showing the action and how it is doing", () => {
        expect([controller.events.at(-1).kind, work(), status().textContent, status().classList.contains("lp-status--bad")]).toEqual(["suspect", null, "connection.saving", false])
      })

      it("has nothing left to say once the server has it", async () => {
        write.resolve(new Response("{}", { status: 200 }))
        await settle()

        expect([queued(), status().textContent]).toEqual([[], ""])
      })

      it("says that the server refused it, keeps it, and sends it once the result is reset", async () => {
        write.resolve(new Response("", { status: 409 }))
        await settle()
        const refused = [status().textContent, status().classList.contains("lp-status--bad"), queued().length]
        answer(reset, () => json(200, { saved: [] }))
        await signal(false)

        expect([refused, queued(), sent("/events").length, status().textContent]).toEqual([["connection.rejected_finished", true, 1], [], 2, "connection.saved"])
      })
    })

    describe("and only a refused write tells of it", () => {
      beforeEach(async () => {
        answer(finished, () => json(409))
        suspect(2)
        await settle()
      })

      it("stops writing and still says the action was refused", () => {
        expect([banner().textContent.trim(), work(), status().textContent, queued().length]).toEqual(["writer.take_over_finished", null, "connection.rejected_finished", 1])
      })
    })

    describe("and its result is reset before the refused page reads the journal", () => {
      const refuse = async (journalAnswer) => {
        let refusals = 1
        respond = (url) => {
          if (url === "/journal") return journalAnswer()
          refusals -= 1
          return refusals < 0 ? json(200, { saved: [] }) : json(409)
        }
        suspect(2)
        await settle()
      }

      it("sends the refused action again", async () => {
        await refuse(() => json(200, reset))

        expect([queued(), sent("/events").length, status().textContent, controller.events.at(-1).kind]).toEqual([[], 2, "connection.saved", "suspect"])
      })

      it("keeps the keys pressed meanwhile", async () => {
        const read = deferred()
        await refuse(() => read.promise)
        press("KeyS")
        read.resolve(new Response(JSON.stringify(reset), { status: 200 }))
        await settle()

        expect([controller.ui.pending.type, queued()]).toEqual(["suspect", []])
      })

      it("sends it on the news of the reset when the journal could not be read before", async () => {
        await refuse(() => json(500))
        const before = [queued().length, status().textContent]
        answer(reset, () => json(200, { saved: [] }))
        await signal(false)

        expect([before, queued(), status().textContent]).toEqual([[1, "connection.rejected_finished"], [], "connection.saved"])
      })

      it("keeps an action saved while an older journal is on its way, and then reads no more", async () => {
        const older = deferred()
        const answers = [older.promise]
        await refuse(() => answers.shift() ?? json(200, { ...reset, events: partway }))
        suspect(3)
        await settle()
        older.resolve(new Response(JSON.stringify(reset), { status: 200 }))
        await settle()
        const reads = sent("/journal").length
        await signal(false)

        expect([queued(), controller.events, reads >= 2, sent("/journal").length - reads]).toEqual([[], partway, true, 0])
      })
    })

    describe("and its result is reset before the journal is read", () => {
      beforeEach(async () => {
        const first = deferred()
        const answers = [first.promise, json(200, reset)]
        respond = () => answers.shift()
        cable.callbacks.received({ scope: "journal", finished: true })
        cable.callbacks.received({ scope: "journal", finished: false })
        first.resolve(new Response(JSON.stringify(finished), { status: 200 }))
        await settle()
      })

      it("keeps writing", () => {
        expect([banner(), work() !== null]).toEqual([null, true])
      })

      it("reads nothing more on its next own change", async () => {
        await signal(false)

        expect(sent("/journal")).toHaveLength(2)
      })
    })
  })

  describe("when this page finishes the game", () => {
    const finish = async () => {
      press("KeyD", { shiftKey: true })
      await flushPromises()
      await tick()
    }
    const posted = (kind) => sent("/events").some((call) => call.body.events.some((event) => event.kind === kind))

    beforeEach(async () => {
      window.location.hash = ""
      await mount({ writer: me })
      controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
    })

    afterEach(() => { window.location.hash = "" })

    it("opens the protocol form once the finish is saved", async () => {
      respond = () => json(200, { saved: [] })
      await finish()

      expect(window.location.hash).toBe("#form")
    })

    it("keeps its screen when the channel tells of its own finish before the answer, then opens the form", async () => {
      const write = deferred()
      respond = (url) => (url === "/journal" ? json(200, { players, events: controller.events, writer: null, finished: true }) : write.promise)
      await finish()
      cable.callbacks.received({ scope: "journal", finished: true })
      await flushPromises()
      const before = [banner(), work() !== null, window.location.hash]
      write.resolve(new Response("{}", { status: 200 }))
      await flushPromises()
      await tick()

      expect([before, banner(), window.location.hash]).toEqual([[null, true, ""], null, "#form"])
    })

    it("hears of a finish elsewhere after its own finish was undone", async () => {
      await finish()
      press("KeyZ", { ctrlKey: true })
      respond = () => json(200, { players, events, writer: null, finished: true })
      cable.callbacks.received({ scope: "journal", finished: true })
      await flushPromises()

      expect([banner().textContent.trim(), work()]).toEqual(["writer.take_over_finished", null])
    })

    it("leaves the finished stage when its finish was refused and the result is reset already", async () => {
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: me, finished: false }) : json(409))
      await finish()

      expect([controller.state.stage, work() !== null, queued(), document.querySelector(".lp-status").textContent, window.location.hash])
        .toEqual(["speech", true, [], "connection.saved", ""])
    })

    it("hears of a finish elsewhere while its own waits behind a refused action", async () => {
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: null, finished: true }) : json(422))
      suspect(2)
      await flushPromises()
      await tick()
      await finish()
      cable.callbacks.received({ scope: "journal", finished: true })
      await flushPromises()

      expect([banner().textContent.trim(), work()]).toEqual(["writer.take_over_finished", null])
    })

    describe("and the game is finished elsewhere before the finish is sent", () => {
      const settle = async () => {
        await flushPromises()
        await tick()
      }
      const kinds = () => queued().flatMap((item) => item.events.map((event) => event.kind))
      const read = (isFinished) => json(200, { players, events, writer: isFinished ? null : me, finished: isFinished })
      const signal = async (isFinished) => {
        cable.callbacks.received({ scope: "journal", finished: isFinished })
        await settle()
      }

      describe("while it waits behind a refused action", () => {
        let reading

        beforeEach(async () => {
          respond = (url) => (url === "/journal" ? reading() : json(422))
          suspect(2)
          await settle()
          await finish()
        })

        describe.each([
          ["the channel tells of it", () => read(true), () => signal(true)],
          ["a new subscription finds it", () => read(true), () => { cable.callbacks.connected(); return settle() }],
          ["the channel tells of it and the journal cannot be read", () => json(500), () => signal(true)],
          ["the result is reset before the journal is read", () => read(false), () => signal(true)]
        ])("and %s", (_name, answer, learn) => {
          beforeEach(async () => {
            reading = answer
            await learn()
          })

          it("drops the finish and keeps the refused action", () => {
            expect(kinds()).toEqual(["suspect"])
          })

          it("does not finish the game again when the refused action is undone after a reset", async () => {
            const { action_id: refused } = controller.events.find((event) => event.kind === "suspect")
            reading = () => read(false)
            await signal(false)
            calls = []
            respond = (url) => (url === "/journal" ? read(false) : json(200, { saved: [] }))
            click(`[data-delete="${refused}"]`)
            await settle()

            expect([posted("game_finished"), queued(), controller.state.stage, controller.connection, window.location.hash])
              .toEqual([false, [], "speech", "saved", ""])
          })
        })

        it("keeps the finish when the channel tells of another change", async () => {
          reading = () => read(false)
          await signal(false)

          expect(kinds()).toEqual(["suspect", "game_finished"])
        })
      })

      describe.each([
        ["the journal cannot be read", () => json(500)],
        ["the result is reset before the journal is read", () => read(false)]
      ])("while it waits behind an action being retried, and %s", (_name, reading) => {
        it("drops the finish on the news alone and sends the rest", async () => {
          const pause = deferred()
          const pauses = [pause.promise]
          controller.queue.sleep = () => pauses.shift() ?? new Promise(() => {})
          respond = (url) => (url === "/journal" ? reading() : json(500))
          suspect(2)
          await finish()
          await signal(true)
          const waiting = kinds()
          respond = (url) => (url === "/journal" ? read(false) : json(200, { saved: [] }))
          pause.resolve()
          await settle()

          expect([waiting, posted("game_finished"), queued(), controller.connection, window.location.hash]).toEqual([["suspect"], false, [], "saved", ""])
        })
      })

      it("keeps a finish on its way when the journal cannot be read, since it may be the one told of", async () => {
        const write = deferred()
        respond = (url) => (url === "/journal" ? json(500) : write.promise)
        await finish()
        await signal(true)
        const waiting = kinds()
        write.resolve(new Response("{}", { status: 200 }))
        await settle()

        expect([waiting, window.location.hash]).toEqual([["game_finished"], "#form"])
      })

      it("drops it while the action ahead is on its way, and stays once that one is saved", async () => {
        const first = deferred()
        respond = (url) => (url === "/journal" ? read(true) : first.promise)
        suspect(2)
        await finish()
        await signal(true)
        const waiting = kinds()
        first.resolve(new Response("{}", { status: 200 }))
        await settle()

        expect([waiting, queued(), sent("/events").length, banner().textContent.trim(), window.location.hash])
          .toEqual([["suspect"], [], 1, "writer.take_over_finished", ""])
      })

      it("does not send it again when it was lost on its way", async () => {
        const pause = deferred()
        const pauses = [pause.promise]
        controller.queue.sleep = () => pauses.shift() ?? new Promise(() => {})
        respond = (url) => (url === "/journal" ? read(true) : Promise.reject(new TypeError("offline")))
        await finish()
        await signal(true)
        pause.resolve()
        await settle()

        expect([sent("/events").length, queued(), banner().textContent.trim(), window.location.hash]).toEqual([1, [], "writer.take_over_finished", ""])
      })
    })

    it("advises a reload when its finish was refused and the journal cannot be read", async () => {
      respond = (url) => (url === "/journal" ? json(500) : json(409))
      await finish()

      expect([document.querySelector(".lp-status").textContent, queued()]).toEqual(["connection.rejected", []])
    })

    describe("after another judge did", () => {
      beforeEach(async () => {
        const write = deferred()
        respond = (url) => (url === "/journal" ? json(200, { players, events, writer: null, finished: true }) : write.promise)
        suspect(2)
        await finish()
        write.resolve(new Response("", { status: 409 }))
        await flushPromises()
        await tick()
      })

      it("shows the finished game and drops its own finish", () => {
        expect([banner().textContent.trim(), work(), controller.state.stage, queued().flatMap((item) => item.events.map((event) => event.kind))])
          .toEqual(["writer.take_over_finished", null, "speech", ["suspect"]])
      })

      it("stays on the page when the rest is sent after a reset", async () => {
        respond = (url) => (url === "/journal" ? json(200, { players, events, writer: me, finished: false }) : json(200, { saved: [] }))
        cable.callbacks.received({ scope: "journal", finished: false })
        await flushPromises()
        await tick()

        expect([queued(), work() !== null, window.location.hash]).toEqual([[], true, ""])
      })
    })

    it("stays when the finish is lost to another writer and the game is taken back", async () => {
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: mafhost, finished: false }) : json(409, { writer: mafhost }))
      await finish()
      respond = (url) => (url === "/journal" ? json(200, { players, events, writer: me, finished: false }) : json(200, { writer: me }))
      click("[data-writer='take_over']")
      click("[data-writer='confirm']")
      await flushPromises()
      await tick()

      expect([banner(), work() !== null, window.location.hash]).toEqual([null, true, ""])
    })

    describe.each([
      ["with Ctrl+Z", () => press("KeyZ", { ctrlKey: true })],
      ["with the delete button of the log", () => click(`[data-delete="${controller.events.at(-1).action_id}"]`)]
    ])("and undoes the finish %s", (_name, undo) => {
      describe("while it waits behind another action", () => {
        const answer = async () => {
          first.resolve(new Response("", { status: 200 }))
          await flushPromises()
          await tick()
        }
        let first

        beforeEach(async () => {
          first = deferred()
          respond = () => first.promise
          suspect(2)
          await finish()
          undo()
        })

        it("stays once the other action is saved", async () => {
          await answer()

          expect([posted("game_finished"), controller.connection, window.location.hash]).toEqual([false, "saved", ""])
        })

        it("opens the protocol form once the game is finished again", async () => {
          await finish()
          await answer()

          expect(window.location.hash).toBe("#form")
        })
      })

      it("stays when the server had refused it", async () => {
        respond = () => json(422)
        await finish()
        undo()
        await flushPromises()

        expect([controller.connection, window.location.hash]).toEqual(["saved", ""])
      })

      it("stays and shows the refusal when it was on its way and finished the game", async () => {
        const saving = deferred()
        respond = (_url, options) => (options.method === "DELETE" ? json(409) : saving.promise)
        await finish()
        undo()
        saving.resolve(new Response("", { status: 200 }))
        await flushPromises()
        await tick()

        expect([posted("game_finished"), controller.connection, window.location.hash]).toEqual([true, "rejected", ""])
      })
    })

    describe.each([
      ["the connection was lost", () => Promise.reject(new TypeError("offline"))],
      ["the server failed", () => json(500)]
    ])("and undoes it after %s", (_name, fail) => {
      const settle = async () => {
        await flushPromises()
        await tick()
      }
      const undo = () => press("KeyZ", { ctrlKey: true })
      const screen = () => [banner() && banner().textContent.trim(), work() !== null, controller.state.stage, window.location.hash]
      const stays = [null, true, "speech", ""]
      const ended = ["writer.take_over_finished", false, "finished", ""]
      let online
      let pause
      let saved
      let arrive

      // The server as far as the finish goes: once saved, it is not deleted and nothing else is written.
      const serve = (url, options = {}) => {
        if (url === "/journal") return json(200, { players, events: [...events, ...saved], writer: saved.length ? null : me, finished: saved.length > 0 })
        if (saved.length) return json(409)
        if (options.method === "POST") arrive(JSON.parse(options.body).events)
        return json(200, { saved: [] })
      }

      const reload = async () => {
        teardown(application)
        online = true
        await mount({ writer: saved.length ? null : me, list: [...events, ...saved], finished: saved.length > 0 })
        await settle()
      }

      const reconnect = async () => {
        online = true
        pause.resolve()
        await settle()
      }

      beforeEach(async () => {
        online = false
        saved = []
        arrive = (written) => { saved = written.filter((event) => event.kind === "game_finished") }
        pause = deferred()
        controller.queue.sleep = () => pause.promise
        respond = (url, options) => (online ? serve(url, options) : fail())
        await finish()
      })

      it("does not finish the game when the finish never arrived", async () => {
        undo()
        await reconnect()

        expect([saved, sent("/events").length, queued(), controller.connection, screen()]).toEqual([[], 1, [], "saved", stays])
      })

      it("does not finish it after a reload either", async () => {
        undo()
        await reload()

        expect([saved, queued(), controller.connection, screen()]).toEqual([[], [], "saved", stays])
      })

      it("sends what the judge does next", async () => {
        undo()
        suspect(2)
        await reconnect()

        expect([sent("/events").at(-1).body.events.map((event) => event.kind), queued(), controller.connection]).toEqual([["suspect"], [], "saved"])
      })

      it("opens the protocol form when the game is finished again", async () => {
        undo()
        await finish()
        await reconnect()

        expect([saved.length, queued(), window.location.hash]).toEqual([1, [], "#form"])
      })

      it("says the game is finished when the finish arrives after its deletion", async () => {
        const { events: late } = sent("/events")[0].body
        undo()
        await reconnect()
        arrive(late)
        cable.callbacks.received({ scope: "journal", finished: true })
        await settle()

        expect([queued(), screen()]).toEqual([[], ended])
      })

      describe("though the finish had arrived", () => {
        beforeEach(() => {
          arrive(sent("/events")[0].body.events)
          undo()
        })

        it("says the game is finished and forgets the undo", async () => {
          await reconnect()

          expect([queued(), screen()]).toEqual([[], ended])
        })

        it("reviews the finished game after a reload, with nothing to send", async () => {
          await reload()

          expect([queued(), controller.connection, controller.reviewing, controller.state.stage]).toEqual([[], "saved", true, "finished"])
        })

        it("keeps what the judge did next and does not finish the game again", async () => {
          suspect(2)
          await finish()
          await reconnect()

          expect([queued().flatMap((item) => item.events.map((event) => event.kind)), controller.texts.connection.rejected, banner().textContent.trim(), window.location.hash])
            .toEqual([["suspect"], "connection.rejected_finished", "writer.take_over_finished", ""])
        })
      })

      describe("and a refused retry", () => {
        let signedIn

        beforeEach(() => {
          signedIn = false
          respond = (url, options) => (signedIn ? serve(url, options) : json(401))
        })

        it("says the game is finished when the finish had arrived", async () => {
          arrive(sent("/events")[0].body.events)
          await reconnect()
          signedIn = true
          undo()
          await settle()

          expect([queued(), screen()]).toEqual([[], ended])
        })

        it("goes on with the game when the finish never arrived", async () => {
          await reconnect()
          signedIn = true
          undo()
          await settle()

          expect([saved, sent("/events").length, queued(), controller.connection, screen()]).toEqual([[], 2, [], "saved", stays])
        })

        it("reports a refusal, not a finished game, while the server refuses the undo too", async () => {
          arrive(sent("/events")[0].body.events)
          await reconnect()
          undo()
          await settle()

          expect([queued().map((item) => item.type), controller.connection, controller.texts.connection.rejected, screen()])
            .toEqual([["delete"], "rejected", "connection.rejected", stays])
        })
      })
    })

    it("opens the protocol form when another unsent action is deleted while the finish waits", async () => {
      const first = deferred()
      respond = () => first.promise
      suspect(2)
      suspect(3)
      await finish()
      click(`[data-delete="${controller.events.at(-2).action_id}"]`)
      first.resolve(new Response("", { status: 200 }))
      await flushPromises()
      await tick()

      expect([controller.events.at(-1).kind, window.location.hash]).toEqual(["game_finished", "#form"])
    })
  })

  describe("on a game in progress with an unsent finish from an earlier visit", () => {
    const finish = { ...over.at(-1), client_id: "f" }

    beforeEach(async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "post", events: [finish] }]))
      await mount({ writer: me, list: partway })
    })

    it("sends the finish", () => {
      expect([sent("/events").map((call) => call.body.events.map((event) => event.kind)), controller.state.stage]).toEqual([[["game_finished"]], "finished"])
    })
  })

  // The server had the finish already: it answers that it is saved, whatever became of the game since.
  describe("on a game with an unsent finish from an earlier visit, once it is saved", () => {
    const finish = { ...over.at(-1), client_id: "f" }
    const visit = async (items, journalAnswer) => {
      window.localStorage.setItem(queueKey, JSON.stringify(items))
      respond = (url) => (url === "/journal" ? json(200, { players, ...journalAnswer }) : json(200, { saved: [] }))
      await mount({ writer: me, list: partway })
      await flushPromises()
      await tick()
    }

    it("goes on with the game when its result was reset since", async () => {
      await visit([{ type: "post", events: [finish] }], { events: partway, writer: me, finished: false })

      expect([queued(), banner(), controller.state.stage, controller.connection]).toEqual([[], null, "speech", "saved"])
    })

    it("shows the finished game otherwise", async () => {
      await visit([{ type: "post", events: [finish] }], { events: [...partway, finish], writer: null, finished: true })

      expect([queued(), banner().textContent.trim(), controller.state.stage]).toEqual([[], "writer.take_over_finished", "finished"])
    })

    it("reads no journal for other unsent actions", async () => {
      await visit([{ type: "post", events: [{ ...partway.at(-1), client_id: "n", action_id: "n" }] }], { events: partway, writer: me, finished: false })

      expect([queued(), sent("/journal")]).toEqual([[], []])
    })
  })

  describe("on a game whose result was reset, with the undo of its finish left in the queue", () => {
    beforeEach(async () => {
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "delete", actionId: "end", finish: true }]))
      respond = () => json(200)
      await mount({ writer: me, list: partway })
      suspect(2)
      await flushPromises()
      await tick()
    })

    it("sends the undo and what the judge does next", () => {
      expect([calls.map((call) => `${call.method} ${call.url}`), queued(), controller.connection]).toEqual([["DELETE /events/end", "POST /events"], [], "saved"])
    })
  })

  describe("on a tap of a button with Shift", () => {
    beforeEach(async () => {
      await mount()
      click('[data-code="KeyF"][data-shift="true"]')
    })

    it("opens the move of the key with Shift", () => {
      expect(controller.ui.pending.type).toBe("cancel_foul")
    })
  })

  describe("on a finished game opened directly", () => {
    const status = () => document.querySelector(".lp-status")
    const chosen = () => document.querySelector("[data-summary-seat]")?.dataset.summarySeat ?? null
    const journalAnswer = (answer) => { respond = (url) => (url === "/journal" ? json(200, { players, writer: null, finished: true, ...answer }) : new Promise(() => {})) }
    const readJournal = async () => {
      cable.callbacks.received({ scope: "journal" })
      await flushPromises()
      await tick()
    }

    describe.each([["finished on the live protocol", over], ["finished on the protocol form partway through the journal", partway]])("%s", (_name, list) => {
      beforeEach(() => mount({ list, finished: true }))

      it("reviews the game with no banner", () => {
        expect([document.querySelector(".lp-picker") !== null, document.querySelector(".lp-log").children.length, banner()]).toEqual([true, list.length, null])
      })

      it("offers no control that writes", () => {
        expect([document.querySelector("[data-delete], [data-cancel], [data-writer], input"), work().querySelector(".lp-act")]).toEqual([null, null])
      })

      it("writes nothing on the recording keys", () => {
        ["KeyF", "Digit3", "Enter", "KeyN", "Digit7", "Space", "KeyV", "KeyQ"].forEach((code) => press(code))
        press("KeyD", { shiftKey: true })

        expect([controller.events, sent("/events")]).toEqual([list, []])
      })

      it("leaves Ctrl+Z to the browser", () => {
        expect([press("KeyZ", { ctrlKey: true }), controller.events, calls]).toEqual([true, list, []])
      })

      it("picks a player by the key of the seat and drops the choice on Escape", () => {
        press("Digit4")
        const picked = chosen()
        press("Escape")

        expect([picked, chosen()]).toEqual(["4", null])
      })

      it("picks a player by a click on the seat", () => {
        click('[data-seat="3"]')

        expect([chosen(), document.querySelector(".lp-filter b").textContent, controller.events]).toEqual(["3", "3 И3", list])
      })

      it("picks a player by a click on their foul", () => {
        click('[data-seat="5"] .lp-dot--on')

        expect([chosen(), controller.hint, controller.events]).toEqual(["5", "", list])
      })

      it("picks a player in the picker", () => {
        click('.lp-pick[data-code="Digit0"]')

        expect(chosen()).toBe("10")
      })

      it("opens the sheet", () => {
        click('[data-tab="sheet"]')

        expect(document.querySelector(".lp-sheet")).not.toBeNull()
      })

      it("keeps the chosen player when the journal is read again", async () => {
        press("Digit4")
        journalAnswer({ events: list })
        cable.callbacks.connected()
        await flushPromises()

        expect([sent("/journal").length, chosen(), banner()]).toEqual([1, "4", null])
      })
    })

    describe("with an empty journal", () => {
      beforeEach(() => mount({ list: [], finished: true }))

      it("reviews it without the console of the deal", () => {
        press("Enter")

        expect([document.querySelector(".lp-picker") !== null, document.querySelector("#lp-deal-text"), controller.events, calls]).toEqual([true, null, [], []])
      })
    })

    describe("whose result is reset while the page is open", () => {
      beforeEach(() => mount({ list: partway, finished: true }))

      it("writes again when nobody leads", async () => {
        journalAnswer({ events: partway, finished: false })
        await readJournal()
        suspect(2)

        expect([document.querySelector(".lp-picker"), controller.events.at(-1).kind, sent("/events").length]).toEqual([null, "suspect", 1])
      })

      it("drops the player chosen in the review", async () => {
        press("Digit4")
        journalAnswer({ events: partway, finished: false })
        await readJournal()
        const { filter } = controller.ui
        journalAnswer({ events: partway, writer: mafhost, finished: false })
        cable.callbacks.received({ scope: "writer", writer: mafhost })
        await flushPromises()
        journalAnswer({ events: over })
        await readJournal()

        expect([filter, document.querySelector(".lp-picker") !== null, chosen()]).toEqual([null, true, null])
      })

      it("keeps the open tab", async () => {
        click('[data-tab="sheet"]')
        journalAnswer({ events: partway, finished: false })
        await readJournal()

        expect(document.querySelector(".lp-sheet")).not.toBeNull()
      })

      it("only shows the game when another writer leads", async () => {
        journalAnswer({ events: partway, writer: mafhost, finished: false })
        await readJournal()
        press("Digit4")

        expect([banner().querySelector(".lp-writer-title").textContent, work(), controller.ui.filter]).toEqual(["writer.read_only_api", null, null])
      })

      it("reviews it again once it is finished again", async () => {
        journalAnswer({ events: partway, writer: mafhost, finished: false })
        await readJournal()
        journalAnswer({ events: over })
        await readJournal()

        expect([banner(), document.querySelector(".lp-picker") !== null]).toEqual([null, true])
      })
    })

    describe("with unsent actions the server already has", () => {
      beforeEach(async () => {
        window.localStorage.setItem(queueKey, JSON.stringify([{ type: "post", events: over.slice(-2, -1) }]))
        respond = () => json(200, { saved: [] })
        await mount({ list: over, finished: true })
        await flushPromises()
        await tick()
      })

      it("clears the queue and stays on the review", () => {
        expect([sent("/events").length, queued(), status().textContent, document.querySelector(".lp-picker") !== null]).toEqual([1, [], "connection.saved", true])
      })
    })

    describe("with unsent actions the server refuses", () => {
      beforeEach(async () => {
        window.localStorage.setItem(queueKey, oldQueue())
        respond = () => json(409)
        await mount({ list: partway, finished: true })
        await flushPromises()
        await tick()
      })

      it("says so and keeps them", () => {
        expect([status().textContent, status().classList.contains("lp-status--bad"), queued().length, controller.events.at(-1).client_id])
          .toEqual(["connection.rejected_finished", true, 1, "old"])
      })

      it("keeps showing them, without sending again, when the journal is read again", async () => {
        journalAnswer({ events: partway })
        await readJournal()

        expect([controller.events.at(-1).client_id, status().textContent, sent("/events").length]).toEqual(["old", "connection.rejected_finished", 1])
      })

      it("sends them once the result is reset", async () => {
        respond = (url) => (url === "/journal" ? json(200, { players, events: partway, writer: null, finished: false }) : json(200, { saved: [] }))
        await readJournal()

        expect([sent("/events").length, queued(), status().textContent]).toEqual([2, [], "connection.saved"])
      })

      it.each([["refuses them for another reason", 422, "connection.rejected"], ["fails", 500, "connection.offline"]])("no longer names a finished game when the server %s after the reset", async (_name, code, shown) => {
        respond = (url) => (url === "/journal" ? json(200, { players, events: partway, writer: null, finished: false }) : json(code))
        await readJournal()
        await tick()
        const { textContent } = status()
        controller.queue.discard()

        expect([textContent, sent("/events").length]).toEqual([shown, 2])
      })

      it("sends them without a claim, to learn from the server whether it lost the game", async () => {
        const released = { ...mafhost, released_at: "2026-12-02T16:00:00.000Z" }
        journalAnswer({ events: partway, writer: released, finished: false })
        await readJournal()
        suspect(2)

        expect(queued().map((item) => item.type)).toEqual(["post", "post"])
      })

      it("drops them with an alert when another writer leads after the reset", async () => {
        journalAnswer({ events: partway, writer: mafhost, finished: false })
        await readJournal()

        expect([document.querySelector(".lp-writer--lost .lp-writer-hint") !== null, queued(), controller.events]).toEqual([true, [], partway])
      })
    })

    describe("with an unsent finish of this page", () => {
      const finish = [{ ...over.at(-1), client_id: "f" }]
      const note = JSON.parse(oldQueue())[0]
      const reset = { players, events: partway, writer: null, finished: false }
      const open = async (items) => {
        window.localStorage.setItem(queueKey, JSON.stringify(items))
        await mount({ list: partway, finished: true })
        await flushPromises()
        await tick()
      }

      describe("and nothing else unsent", () => {
        beforeEach(() => open([{ type: "post", events: finish }]))

        it("forgets the finish without sending it", () => {
          expect([sent("/events"), queued(), controller.events, status().textContent]).toEqual([[], [], partway, "connection.saved"])
        })

        it("does not finish the game again once the result is reset", async () => {
          respond = (url) => (url === "/journal" ? json(200, reset) : json(200, { saved: [] }))
          await readJournal()

          expect([sent("/events"), controller.state.stage, status().textContent]).toEqual([[], "speech", "connection.saved"])
        })
      })

      it("sends the other actions of the queue once the result is reset", async () => {
        respond = () => json(409)
        await open([{ type: "post", events: [...note.events, ...finish] }])
        const refused = status().textContent
        respond = (url) => (url === "/journal" ? json(200, reset) : json(200, { saved: [] }))
        await readJournal()

        expect([refused, sent("/events").at(-1).body.events.map((event) => event.kind), queued(), status().textContent])
          .toEqual(["connection.rejected_finished", ["note"], [], "connection.saved"])
      })

      it("keeps saying the connection is lost after a reset while another action still waits to be sent again", async () => {
        respond = () => json(500)
        await open([note, { type: "post", events: finish }])
        respond = (url) => (url === "/journal" ? json(200, reset) : json(500))
        await readJournal()

        expect([status().textContent, queued()]).toEqual(["connection.offline", [{ ...note, unanswered: true }]])
      })
    })

    describe("with an unsent undo the server refuses", () => {
      beforeEach(async () => {
        window.localStorage.setItem(queueKey, JSON.stringify([{ type: "delete", actionId: "a1" }]))
        respond = () => json(409)
        await mount({ list: events, finished: true })
        await flushPromises()
        await tick()
      })

      it("says the game is finished and the undo is not saved", () => {
        expect([status().textContent, queued().length]).toEqual(["connection.rejected_finished", 1])
      })
    })

    describe("with an unsent undo of the roles", () => {
      const withRoles = players.map((player) => ({ ...player, role_code: "peace" }))
      const undone = events.map((event) => (event.kind === "roles" ? { ...event, metadata: { ...event.metadata, previous_roles: { 1: "don" } } } : event))

      beforeEach(async () => {
        window.localStorage.setItem(queueKey, JSON.stringify([{ type: "delete", actionId: "a1" }]))
        await mount({ list: undone, finished: true })
        journalAnswer({ players: withRoles, events: undone })
        await readJournal()
      })

      it("shows the players as the undo leaves them when the journal is read again", () => {
        expect([controller.players[0].role_code, controller.events.map((event) => event.action_id)]).toEqual(["don", ["a0"]])
      })
    })
  })

  describe("deleting the actions a finished game refused", () => {
    const note = { client_id: "n", action_id: "n", kind: "note", phase: "day", day_number: 1, actor_seat: null, target_seats: [], text: "x", metadata: {} }
    const unsent = [{ type: "post", events: [note] }, { type: "delete", actionId: "a4" }]
    const control = () => document.querySelector(".lp-top [data-writer='ask_discard']")
    const dialog = () => document.querySelector("[role='dialog']")
    const button = (action) => document.querySelector(`[data-writer='${action}']`)
    const status = () => document.querySelector(".lp-status").textContent
    const settle = async () => {
      await flushPromises()
      await tick()
    }
    const answer = (journalBody, write) => { respond = (url) => (url === "/journal" ? json(200, { players, writer: null, finished: true, ...journalBody }) : write()) }
    const news = async (data) => {
      cable.callbacks.received({ scope: "journal", ...data })
      await settle()
    }
    const ask = () => {
      control().focus()
      control().click()
    }

    beforeEach(() => { window.location.hash = "" })

    afterEach(() => { window.location.hash = "" })

    describe("on a page opened on the finished game", () => {
      const open = async () => {
        window.localStorage.setItem(queueKey, JSON.stringify(unsent))
        await mount({ list: partway, finished: true })
        controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
        await settle()
      }

      beforeEach(async () => {
        answer({ events: partway }, () => json(409))
        await open()
      })

      it("offers it beside the status, with no question yet", () => {
        expect([status(), control().textContent, dialog()]).toEqual(["connection.rejected_finished", "writer.discard", null])
      })

      it("asks first, naming how many actions go, with the focus on the way out", () => {
        ask()

        expect([dialog().querySelector("p").textContent, document.activeElement, queued()]).toEqual(["writer.discard_text_other", button("keep"), unsent])
      })

      it("keeps the actions on Cancel and gives the focus back", () => {
        ask()
        button("keep").click()

        expect([dialog(), document.activeElement, queued(), status()]).toEqual([null, control(), unsent, "connection.rejected_finished"])
      })

      it("keeps them on Escape and gives the focus back", () => {
        ask()
        press("Escape")

        expect([dialog(), document.activeElement, queued()]).toEqual([null, control(), unsent])
      })

      it("keeps the keys of the review off while it asks", () => {
        ask()
        press("Digit2")
        const during = [controller.ui.filter, dialog() !== null]
        press("Escape")
        press("Digit2")

        expect([during, controller.ui.filter]).toEqual([[null, true], 2])
      })

      it("leaves the keys to the buttons of the question", () => {
        ask()

        expect([press("Enter"), press("Space"), press("Tab")]).toEqual([true, true, true])
      })

      it("keeps the question and its focus when the journal is read again", async () => {
        ask()
        await news({ finished: true })

        expect([dialog() !== null, document.activeElement]).toEqual([true, button("keep")])
      })

      it("deletes them for good and shows the server's journal, without leaving the page", async () => {
        ask()
        const before = calls.length
        button("discard").click()
        await settle()

        expect([queued(), controller.events, status(), control(), dialog(), calls.length - before, window.location.hash])
          .toEqual([[], partway, "connection.saved", null, null, 0, ""])
      })

      it("has nothing to say or send on the next visit", async () => {
        ask()
        button("discard").click()
        teardown(application)
        calls = []
        await mount({ list: partway, finished: true })
        await settle()

        expect([calls, status(), control()]).toEqual([[], "connection.saved", null])
      })

      it("sends nothing once the result is reset after that", async () => {
        ask()
        button("discard").click()
        const before = sent("/events").length
        answer({ events: partway, writer: me, finished: false }, () => json(200, { saved: [] }))
        await news({ finished: false })

        expect([sent("/events").length - before, controller.events, work() !== null, status()]).toEqual([0, partway, true, "connection.saved"])
      })

      describe("with the result reset while it asks", () => {
        beforeEach(async () => {
          ask()
          answer({ events: partway, writer: me, finished: false }, () => json(200, { saved: [] }))
          await news({ finished: false })
        })

        it("closes the question and sends the actions", () => {
          expect([dialog(), control(), queued(), status()]).toEqual([null, null, [], "connection.saved"])
        })

        it("gives the keys back", () => {
          press("KeyS")

          expect(controller.ui.pending.type).toBe("suspect")
        })

        it("does not ask again by itself once the game is finished and refuses another action", async () => {
          answer({ events: partway }, () => json(409))
          suspect(2)
          await settle()

          expect([control() !== null, dialog()]).toEqual([true, null])
        })
      })

      it("closes the question when another writer leads after the reset", async () => {
        ask()
        answer({ events: partway, writer: mafhost, finished: false }, () => json(409))
        await news({ finished: false })

        expect([dialog(), control(), document.querySelector(".lp-writer--lost") !== null]).toEqual([null, null, true])
      })
    })

    it("offers it on a finished game even when the journal cannot be read again", async () => {
      window.localStorage.setItem(queueKey, JSON.stringify(unsent))
      respond = (url) => json(url === "/journal" ? 500 : 409)
      await mount({ list: partway, finished: true })
      await settle()

      expect([status(), control() !== null]).toEqual(["connection.rejected_finished", true])
    })

    it("does not rebuild the screen of a running game when only the status changes", async () => {
      await mount({ writer: me })
      const top = document.querySelector(".lp-top")
      controller.connectionChanged("offline")

      expect([document.querySelector(".lp-top") === top, status(), controller.element.firstChild === top]).toEqual([true, "connection.offline", true])
    })

    describe("on the page that was writing", () => {
      beforeEach(async () => {
        await mount({ writer: me })
        controller.element.dataset.liveProtocolAfterFinishUrlValue = "#form"
        answer({ events: partway }, () => json(409))
        suspect(2)
        await settle()
      })

      it("offers it beside the status", () => {
        expect([status(), control() !== null, work()]).toEqual(["connection.rejected_finished", true, null])
      })

      it("closes the question on Escape", () => {
        ask()
        press("Escape")

        expect([dialog(), queued().length]).toEqual([null, 1])
      })

      it("shows the finished game without them and with no status", () => {
        ask()
        button("discard").click()

        expect([queued(), controller.events, status(), control(), dialog(), banner().textContent.trim(), window.location.hash])
          .toEqual([[], partway, "", null, null, "writer.take_over_finished", ""])
      })
    })

    it("shows the players as the server has them once an undo of the roles is deleted", async () => {
      const withRoles = players.map((player) => ({ ...player, role_code: "peace" }))
      const undone = events.map((event) => (event.kind === "roles" ? { ...event, metadata: { ...event.metadata, previous_roles: { 1: "don" } } } : event))
      window.localStorage.setItem(queueKey, JSON.stringify([{ type: "delete", actionId: "a1" }]))
      answer({ players: withRoles, events: undone }, () => json(409))
      await mount({ list: undone, finished: true })
      await settle()
      const before = controller.players[0].role_code
      ask()
      button("discard").click()

      expect([before, controller.players[0].role_code, controller.events]).toEqual(["don", "peace", undone])
    })

    describe("is not offered", () => {
      it.each([
        ["while the connection is lost", () => Promise.reject(new TypeError("offline")), "connection.offline"],
        ["while the actions are on their way", () => new Promise(() => {}), "connection.saving"],
        ["when the server refuses them for another reason", () => json(422), "connection.rejected"]
      ])("%s", async (_name, write, shown) => {
        window.localStorage.setItem(queueKey, JSON.stringify(unsent))
        answer({ events }, write)
        await mount({ list: events, finished: true })
        await settle()

        expect([status(), control()]).toEqual([shown, null])
      })

      it("in a running game that refused an action", async () => {
        await mount({ writer: me })
        respond = () => json(422)
        suspect(2)
        await settle()

        expect([status(), control()]).toEqual(["connection.rejected", null])
      })

      it("until the journal shows the game finished", async () => {
        await mount({ writer: me })
        respond = (url) => (url === "/journal" ? json(500) : json(409))
        suspect(2)
        await settle()

        expect([status(), control()]).toEqual(["connection.rejected_finished", null])
      })

      it("when another writer took the game", async () => {
        await mount({ writer: me })
        answer({ events, writer: mafhost, finished: false }, () => json(409, { writer: mafhost }))
        suspect(2)
        await settle()

        expect([document.querySelector(".lp-writer--lost") !== null, control()]).toEqual([true, null])
      })

      it("when only a finish was refused", async () => {
        await mount({ writer: me })
        answer({ events: over }, () => json(409))
        press("KeyD", { shiftKey: true })
        await settle()

        expect([queued(), control()]).toEqual([[], null])
      })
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
