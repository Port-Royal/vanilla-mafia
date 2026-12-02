import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { teardown } from "../support/stimulus.js"
import ProtocolLogController from "../../../app/javascript/controllers/protocol_log_controller.js"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))
const texts = new Proxy({}, { get: (_target, name) => new Proxy({}, { get: (_t, inner) => `${String(name)}.${String(inner)}` }) })
const actions = [
  { type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] },
  { type: "suspect", seats: [4] }, { type: "claim", actor: 9, role: "sheriff" }, { type: "finish_game", result: "draw" }
]
const events = actions.reduce((done, action) => [...done, ...decide(replay(players, done), action).events], [])

class TestController extends ProtocolLogController {
  get textsValue() { return texts }
}

describe("ProtocolLogController", () => {
  let application

  const select = () => document.querySelector("#log select")
  const hits = () => [...document.querySelectorAll("#log .lp-entry--hit")].map((entry) => entry.textContent.match(/log\.kind_(\w+)/)[1])
  const pick = (value) => {
    select().value = value
    select().dispatchEvent(new Event("change", { bubbles: true }))
  }

  beforeEach(async () => {
    document.body.innerHTML = `<div id="log" data-controller="protocol-log"
      data-protocol-log-players-value='${JSON.stringify(players)}'
      data-protocol-log-events-value='${JSON.stringify(events)}'></div>`
    application = Application.start()
    application.register("protocol-log", TestController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  it("shows the log of the game with nobody highlighted", () => {
    expect([document.querySelectorAll("#log .lp-entry").length, hits()]).toEqual([events.length, []])
  })

  it("highlights the records of the chosen player", () => {
    pick("4")

    expect(hits()).toEqual(["suspect"])
  })

  it("moves the highlight to another player", () => {
    pick("4")
    pick("9")

    expect(hits()).toEqual(["claim"])
  })

  it("keeps the picker in place, so it keeps the focus", () => {
    const before = select()
    pick("4")

    expect(select()).toBe(before)
  })

  it("clears the highlight when nobody is chosen again", () => {
    pick("4")
    pick("")

    expect(hits()).toEqual([])
  })

  it("shows the chosen player's summary", () => {
    pick("9")

    expect(document.querySelector("#log [data-summary-seat]").dataset.summarySeat).toBe("9")
  })

  it("ignores a change made outside the picker", () => {
    pick("4")
    const field = document.createElement("input")
    document.querySelector("#log").append(field)
    field.dispatchEvent(new Event("change", { bubbles: true }))

    expect(hits()).toEqual(["suspect"])
  })

  it("stops listening once disconnected", () => {
    const element = document.querySelector("#log")
    const picker = select()
    element.removeAttribute("data-controller")
    return Promise.resolve().then(() => {
      picker.value = "4"
      picker.dispatchEvent(new Event("change", { bubbles: true }))

      expect(element.querySelectorAll(".lp-entry--hit").length).toBe(0)
    })
  })
})
