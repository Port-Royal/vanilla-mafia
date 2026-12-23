import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { stopApplication, teardown } from "../support/stimulus.js"
import LiveProtocolController from "../../../app/javascript/controllers/live_protocol_controller.js"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"
import { emptyUi } from "../../../app/javascript/live_protocol/console.js"

const cable = vi.hoisted(() => ({ callbacks: null }))

vi.mock("@rails/actioncable", () => ({
  createConsumer: () => ({ subscriptions: { create: (_params, callbacks) => { cable.callbacks = callbacks; return { unsubscribe() {} } } } })
}))

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))
const texts = new Proxy({}, { get: (_target, name) => (name === "seats" ? "" : new Proxy({}, { get: (_t, inner) => `${String(name)}.${String(inner)}` })) })
const actions = [{ type: "finish_deal", mode: "static", seats: [5], text: "план" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
const journal = (list) => list.reduce((done, action, index) =>
  [...done, ...decide(replay(players, done), action).events.map((event) => ({ ...event, action_id: `a${index}` }))], [])
const events = journal(actions)

class TestController extends LiveProtocolController {
  get textsValue() { return texts }
}

describe("LiveProtocolController scroll positions", () => {
  let application

  const columns = () => document.querySelectorAll(".lp-col")
  const seats = () => columns()[0]
  const side = () => columns()[2]
  const key = (type, code) => document.dispatchEvent(new KeyboardEvent(type, { code, bubbles: true }))
  const clickTab = (name) => document.querySelector(`[data-tab="${name}"]`).click()

  beforeEach(async () => {
    window.localStorage.clear()
    document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
      data-live-protocol-players-value='${JSON.stringify(players)}'
      data-live-protocol-events-value='${JSON.stringify(events)}'
      data-live-protocol-game-id-value="1"
      data-live-protocol-events-url-value="/events"></div>`
    application = Application.start()
    application.register("live-protocol", TestController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  describe("when the log is scrolled and H is held and released", () => {
    beforeEach(() => {
      side().scrollTop = 120
      seats().scrollTop = 30
    })

    it("keeps the log offset while roles are revealed", () => {
      key("keydown", "KeyH")

      expect(side().scrollTop).toBe(120)
    })

    it("re-renders with roles shown", () => {
      key("keydown", "KeyH")

      expect(document.querySelector(".lp-role[data-role]")).not.toBeNull()
    })

    it("keeps the log offset after release", () => {
      key("keydown", "KeyH")
      key("keyup", "KeyH")

      expect(side().scrollTop).toBe(120)
    })

    it("keeps the seat list offset", () => {
      key("keydown", "KeyH")

      expect(seats().scrollTop).toBe(30)
    })
  })

  describe("when switching tabs", () => {
    beforeEach(() => {
      side().scrollTop = 120
      clickTab("sheet")
    })

    it("opens the other tab at its own offset", () => {
      expect(side().scrollTop).toBe(0)
    })

    it("restores the first tab's offset on return", () => {
      side().scrollTop = 40
      clickTab("log")

      expect(side().scrollTop).toBe(120)
    })

    it("remembers the second tab's offset", () => {
      side().scrollTop = 40
      clickTab("log")
      clickTab("sheet")

      expect(side().scrollTop).toBe(40)
    })
  })
})

describe("LiveProtocolController numpad Enter", () => {
  let application
  let controller

  const mount = async (list) => {
    document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
      data-live-protocol-players-value='${JSON.stringify(players)}'
      data-live-protocol-events-value='${JSON.stringify(list)}'
      data-live-protocol-game-id-value="1"
      data-live-protocol-events-url-value="/events"></div>`
    application = Application.start()
    application.register("live-protocol", TestController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("lp"), "live-protocol")
  }
  const press = (code, target = document) => target.dispatchEvent(new KeyboardEvent("keydown", { code, bubbles: true, cancelable: true }))
  const field = (id) => document.getElementById(id)
  const lastKind = () => controller.events.at(-1).kind
  const undo = () => document.dispatchEvent(new KeyboardEvent("keydown", { code: "KeyZ", ctrlKey: true, bubbles: true, cancelable: true }))

  beforeEach(() => {
    window.localStorage.clear()
    vi.stubGlobal("fetch", () => new Promise(() => {}))
  })

  afterEach(() => {
    teardown(application)
    vi.unstubAllGlobals()
  })

  describe("on the page", () => {
    beforeEach(async () => {
      await mount(events)
      press("KeyS")
      press("Numpad2")
    })

    it("saves the pending action", () => {
      press("NumpadEnter")

      expect(lastKind()).toBe("suspect")
    })

    it("takes the key from the browser", () => {
      expect(press("NumpadEnter")).toBe(false)
    })
  })

  describe("with another speaker picked by a click after an actor", () => {
    beforeEach(async () => {
      await mount(events)
      press("KeyA")
      press("Digit9")
      document.querySelector('[data-seat="3"]').click()
    })

    it("moves the speech", () => {
      expect(controller.state.speaker).toBe(3)
    })

    it("drops the actor", () => {
      expect(controller.ui.actor).toBeNull()
    })
  })

  describe("with a seat clicked while a move is typed", () => {
    beforeEach(async () => {
      await mount(events)
      press("KeyS")
      document.querySelector('[data-seat="3"]').click()
    })

    it("takes the seat into the move", () => {
      expect(controller.ui.pending.seats).toEqual([3])
    })

    it("keeps the speech", () => {
      expect(controller.state.speaker).toBe(1)
    })
  })

  describe("with a claim tapped and then its player's seat", () => {
    beforeEach(async () => {
      await mount(events)
      document.querySelector('[data-code="KeyO"]').click()
      document.querySelector('[data-seat="9"]').click()
      document.querySelector('.lp-prompt [data-code="KeyS"]').click()
    })

    it("saves the claim of that player", () => {
      expect(controller.events.at(-1)).toMatchObject({ kind: "claim", actor_seat: 9, metadata: { role: "sheriff", speech_seat: 1 } })
    })

    it("keeps the speech", () => {
      expect(controller.state.speaker).toBe(1)
    })
  })

  describe("with a claim tapped and then the speaker's seat", () => {
    beforeEach(async () => {
      await mount(events)
      document.querySelector('[data-code="KeyO"]').click()
      document.querySelector('[data-seat="9"]').click()
      document.querySelector('[data-seat="1"]').click()
    })

    it("gives the claim back to the speaker", () => {
      expect([controller.ui.actor, controller.ui.pending.type]).toEqual([null, "claim"])
    })

    it("names the speaker in the prompt", () => {
      expect(document.querySelector(".lp-prompt .lp-by").textContent).toBe("pending.by 1 И1")
    })

    it("keeps the speech", () => {
      expect(controller.state.speaker).toBe(1)
    })
  })

  describe("with a claim tapped by mistake", () => {
    beforeEach(async () => {
      await mount(events)
      document.querySelector('[data-code="KeyO"]').click()
    })

    it("cancels it with the Esc button", () => {
      document.querySelector('.lp-prompt [data-code="Escape"]').click()

      expect(controller.ui.pending).toBeNull()
    })

    it("saves nothing on a tap of a locked speech button", () => {
      document.querySelector('.lp-actions:not(.lp-prompt *) [data-code="KeyS"]').click()

      expect([controller.events.length, controller.ui.pending.type]).toEqual([events.length, "claim"])
    })
  })

  describe("with a move tapped, then A, its player's seat and a target", () => {
    beforeEach(async () => {
      await mount(events)
      document.querySelector('[data-code="KeyS"]').click()
      document.querySelector('[data-code="KeyA"]').click()
      document.querySelector('[data-seat="9"]').click()
      document.querySelector('[data-seat="3"]').click()
      document.querySelector('.lp-prompt [data-code="Enter"]').click()
    })

    it("saves the move of that player", () => {
      expect(controller.events.at(-1)).toMatchObject({ kind: "suspect", actor_seat: 9, target_seats: [3] })
    })
  })

  describe("in the pending text field", () => {
    beforeEach(async () => {
      await mount(events)
      press("KeyM")
      field("lp-pending-text").value = "заметка"
    })

    it("saves the text", () => {
      press("NumpadEnter", field("lp-pending-text"))

      expect(lastKind()).toBe("note")
    })

    it("closes the field", () => {
      press("NumpadEnter", field("lp-pending-text"))

      expect(field("lp-pending-text")).toBeNull()
    })

    it("leaves other keys to the field", () => {
      press("KeyA", field("lp-pending-text"))

      expect(field("lp-pending-text")).not.toBeNull()
    })
  })

  describe("in the leaving speech", () => {
    const leaving = [...actions, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }]

    beforeEach(async () => {
      await mount(journal(leaving))
    })

    it("leaves the keys to the console", () => {
      expect(document.activeElement).not.toBe(field("lp-will"))
    })

    it("goes to the will text on T", () => {
      press("KeyT")

      expect(document.activeElement).toBe(field("lp-will"))
    })

    describe("with a will put together", () => {
      beforeEach(() => {
        press("KeyS")
        press("Digit9")
        press("KeyT")
        field("lp-will").value = "план"
        field("lp-will").dispatchEvent(new Event("input", { bubbles: true }))
      })

      it("shows the will as it is typed", () => {
        expect(field("lp-will-preview").textContent).toBe("leaving.sheriff: 9; leaving.plan: план")
      })

      it("saves it on Enter in the field", () => {
        press("Enter", field("lp-will"))

        expect(controller.events.at(-1)).toMatchObject({ kind: "will", text: "план", metadata: { sheriff: 9, wheel: null, red: [], black: [] } })
      })

      it("leaves the field on Esc and keeps the will", () => {
        press("Escape", field("lp-will"))

        expect([document.activeElement === field("lp-will"), controller.ui.will.text]).toEqual([false, "план"])
      })

      it("clears the will once it is saved", () => {
        press("Enter", field("lp-will"))

        expect(controller.ui.will).toEqual(emptyUi().will)
      })

      it("keeps the will through a foul in the leaving speech", () => {
        press("Escape", field("lp-will"))
        press("KeyF")
        press("Digit2")

        expect([lastKind(), controller.ui.will.sheriff]).toEqual(["foul", 9])
      })

      it("keeps the will when only the best move is undone", () => {
        undo()

        expect(controller.ui.will).toMatchObject({ sheriff: 9, text: "план" })
      })

      it("drops the will when the night is undone", () => {
        undo()
        undo()

        expect(controller.ui.will).toEqual(emptyUi().will)
      })

      it("drops the will when the leaving speech ends", () => {
        press("Escape", field("lp-will"))
        press("Space")

        expect(controller.ui.will).toEqual(emptyUi().will)
      })
    })

    describe("with a will the machine refuses", () => {
      beforeEach(() => {
        controller.ui = { ...controller.ui, will: { ...controller.ui.will, sheriff: 5, text: "план" } }
        press("Enter")
      })

      it("saves nothing", () => {
        expect(lastKind()).toBe("best_move")
      })

      it("keeps the will to be corrected", () => {
        expect(controller.ui.will).toMatchObject({ sheriff: 5, text: "план" })
      })
    })
  })

  describe("with a seat clicked while the roles are given", () => {
    beforeEach(async () => {
      await mount(journal(actions.slice(0, 1)))
      document.querySelector('[data-seat="5"]').click()
    })

    it("marks it", () => {
      expect(controller.ui.marks).toEqual([5])
    })
  })

  describe("in the deal text field", () => {
    beforeEach(async () => {
      await mount(journal([]))
      press("KeyW")
      field("lp-deal-text").value = "план"
      field("lp-deal-text").dispatchEvent(new Event("input", { bubbles: true }))
    })

    it("finishes the deal", () => {
      press("NumpadEnter", field("lp-deal-text"))

      expect(controller.state.stage).toBe("roles")
    })

    it("takes the key from the browser", () => {
      expect(press("NumpadEnter", field("lp-deal-text"))).toBe(false)
    })
  })
})

describe("LiveProtocolController connection mark", () => {
  let application

  const element = () => document.getElementById("lp")

  beforeEach(async () => {
    window.localStorage.clear()
    document.body.innerHTML = `<div id="lp" data-controller="live-protocol"
      data-live-protocol-players-value='${JSON.stringify(players)}'
      data-live-protocol-events-value='${JSON.stringify(events)}'
      data-live-protocol-game-id-value="1"
      data-live-protocol-events-url-value="/events"></div>`
    application = Application.start()
    application.register("live-protocol", TestController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  it("marks its element as connected once the console is drawn", () => {
    expect([element().dataset.liveProtocolConnected, element().querySelectorAll(".lp-col").length > 0]).toEqual(["true", true])
  })

  it("clears the mark on disconnect", () => {
    stopApplication(application)

    expect(element().dataset.liveProtocolConnected).toBeUndefined()
  })

  it("does not mark the subscription before the channel confirms it", () => {
    expect(element().dataset.liveProtocolSubscribed).toBeUndefined()
  })

  describe("when the channel confirms the subscription", () => {
    beforeEach(() => cable.callbacks.connected())

    it("marks its element as subscribed", () => {
      expect(element().dataset.liveProtocolSubscribed).toBe("true")
    })

    it("clears the mark when the connection drops", () => {
      cable.callbacks.disconnected()

      expect(element().dataset.liveProtocolSubscribed).toBeUndefined()
    })

    it("clears the mark on disconnect", () => {
      stopApplication(application)

      expect(element().dataset.liveProtocolSubscribed).toBeUndefined()
    })
  })
})
