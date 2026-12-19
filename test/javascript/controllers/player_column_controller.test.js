import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { teardown } from "../support/stimulus.js"
import PlayerColumnController from "../../../app/javascript/controllers/player_column_controller.js"

describe("PlayerColumnController", () => {
  let application
  let event

  // Each row: the player, the role (the next field in natural order) and a hidden input that is never focused.
  const html = `
    <button id="before">Before</button>
    <table>
      <tbody data-controller="player-column">
        ${[1, 2, 3].map((seat) => `
          <tr>
            <td><input id="player-${seat}" data-player-column-target="input" data-action="keydown->player-column#tab"></td>
            <td class="result"><select id="role-${seat}"></select><input type="hidden" value="0"></td>
          </tr>`).join("")}
      </tbody>
    </table>
    <button id="after">After</button>
  `

  const player = (seat) => document.getElementById(`player-${seat}`)
  const role = (seat) => document.getElementById(`role-${seat}`)
  const fill = (...seats) => seats.forEach((seat) => { player(seat).value = `Player ${seat}` })
  // The reduced layout of a game kept live: the result cells are hidden.
  const reduce = () => document.querySelectorAll("td.result").forEach((cell) => { cell.hidden = true })
  const press = async (seat, options = {}) => {
    player(seat).focus()
    event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true, ...options })
    player(seat).dispatchEvent(event)
    await Promise.resolve()
  }
  const moved = () => [event.defaultPrevented, document.activeElement]

  beforeEach(async () => {
    document.body.innerHTML = html
    application = Application.start()
    application.register("player-column", PlayerColumnController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  describe("with the reduced layout", () => {
    beforeEach(() => {
      reduce()
      fill(1, 2, 3)
    })

    describe("when Tab is pressed on a seat's player", () => {
      beforeEach(async () => press(1))

      it("moves to the next seat's player, filled or not", () => {
        expect(moved()).toEqual([true, player(2)])
      })
    })

    describe("when Shift+Tab is pressed on a seat's player", () => {
      beforeEach(async () => press(3, { shiftKey: true }))

      it("moves to the previous seat's player", () => {
        expect(moved()).toEqual([true, player(2)])
      })
    })

    // The browser takes it from there, to the next field after the table.
    describe("when Tab is pressed on the last seat", () => {
      beforeEach(async () => press(3))

      it("leaves the key to the browser", () => {
        expect(moved()).toEqual([false, player(3)])
      })
    })

    describe("when Shift+Tab is pressed on the first seat", () => {
      beforeEach(async () => press(1, { shiftKey: true }))

      it("leaves the key to the browser", () => {
        expect(moved()).toEqual([false, player(1)])
      })
    })
  })

  // A row's disabled fields are skipped by the browser too, so the row has nothing else to fill.
  describe("with the row's other fields disabled", () => {
    beforeEach(async () => {
      fill(1, 2, 3)
      role(1).disabled = true
      await press(1)
    })

    it("moves to the next seat's player", () => {
      expect(moved()).toEqual([true, player(2)])
    })
  })

  describe("with the full layout", () => {
    describe("while the names are entered", () => {
      beforeEach(async () => {
        fill(1)
        await press(1)
      })

      it("moves to the next seat's empty player", () => {
        expect(moved()).toEqual([true, player(2)])
      })
    })

    // The results of a seat are entered across its row.
    describe("when the next seat's player is filled", () => {
      beforeEach(async () => {
        fill(1, 2)
        await press(1)
      })

      it("leaves the key to the browser, which moves to the seat's role", () => {
        expect(moved()).toEqual([false, player(1)])
      })
    })

    describe("when Shift+Tab is pressed and the previous seat's player is empty", () => {
      beforeEach(async () => {
        fill(3)
        await press(3, { shiftKey: true })
      })

      it("moves to the previous seat's player", () => {
        expect(moved()).toEqual([true, player(2)])
      })
    })

    describe("when Shift+Tab is pressed and the previous seat's player is filled", () => {
      beforeEach(async () => {
        fill(2, 3)
        await press(3, { shiftKey: true })
      })

      it("leaves the key to the browser, which moves back along the previous row", () => {
        expect(moved()).toEqual([false, player(3)])
      })
    })

    describe("when a player holds only spaces", () => {
      beforeEach(async () => {
        fill(1)
        player(2).value = "  "
        await press(1)
      })

      it("counts it as empty", () => {
        expect(moved()).toEqual([true, player(2)])
      })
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
      expect(moved()).toEqual([false, player(1)])
    })
  })

  // Ctrl+Tab and Alt+Tab belong to the browser and the system.
  describe("when Tab is pressed with a modifier", () => {
    for (const modifier of ["ctrlKey", "altKey", "metaKey"]) {
      describe(`with ${modifier}`, () => {
        beforeEach(async () => press(1, { [modifier]: true }))

        it("leaves the key alone", () => {
          expect(moved()).toEqual([false, player(1)])
        })
      })
    }
  })
})
