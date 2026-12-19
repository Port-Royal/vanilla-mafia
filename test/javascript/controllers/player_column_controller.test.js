import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { teardown } from "../support/stimulus.js"
import PlayerColumnController from "../../../app/javascript/controllers/player_column_controller.js"

describe("PlayerColumnController", () => {
  let application
  let event

  const html = `
    <button id="before">Before</button>
    <table>
      <tbody data-controller="player-column">
        ${[1, 2, 3].map((seat) => `
          <tr>
            <td><input id="player-${seat}" data-player-column-target="input" data-action="keydown->player-column#tab"></td>
            <td><select id="role-${seat}"></select></td>
          </tr>`).join("")}
      </tbody>
    </table>
    <button id="after">After</button>
  `

  const player = (seat) => document.getElementById(`player-${seat}`)
  const press = async (seat, options = {}) => {
    player(seat).focus()
    event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true, ...options })
    player(seat).dispatchEvent(event)
    await Promise.resolve()
  }

  beforeEach(async () => {
    document.body.innerHTML = html
    application = Application.start()
    application.register("player-column", PlayerColumnController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  describe("when Tab is pressed on a seat's player", () => {
    beforeEach(async () => press(1))

    it("moves to the next seat's player", () => {
      expect(document.activeElement).toBe(player(2))
    })

    it("keeps the browser from moving to the seat's role", () => {
      expect(event.defaultPrevented).toBe(true)
    })
  })

  describe("when Shift+Tab is pressed on a seat's player", () => {
    beforeEach(async () => press(3, { shiftKey: true }))

    it("moves to the previous seat's player", () => {
      expect(document.activeElement).toBe(player(2))
    })
  })

  // The browser takes it from there, to the next field after the player.
  describe("when Tab is pressed on the last seat", () => {
    beforeEach(async () => press(3))

    it("leaves the key to the browser", () => {
      expect([event.defaultPrevented, document.activeElement]).toEqual([false, player(3)])
    })
  })

  describe("when Shift+Tab is pressed on the first seat", () => {
    beforeEach(async () => press(1, { shiftKey: true }))

    it("leaves the key to the browser", () => {
      expect([event.defaultPrevented, document.activeElement]).toEqual([false, player(1)])
    })
  })

  describe("when another key is pressed", () => {
    beforeEach(async () => {
      player(1).focus()
      event = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true })
      player(1).dispatchEvent(event)
      await Promise.resolve()
    })

    it("does nothing", () => {
      expect([event.defaultPrevented, document.activeElement]).toEqual([false, player(1)])
    })
  })

  // Ctrl+Tab and Alt+Tab belong to the browser and the system.
  describe("when Tab is pressed with a modifier", () => {
    for (const modifier of ["ctrlKey", "altKey", "metaKey"]) {
      describe(`with ${modifier}`, () => {
        beforeEach(async () => press(1, { [modifier]: true }))

        it("leaves the key alone", () => {
          expect([event.defaultPrevented, document.activeElement]).toEqual([false, player(1)])
        })
      })
    }
  })
})
