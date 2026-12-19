import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { teardown } from "../support/stimulus.js"
import ProtocolLayoutController from "../../../app/javascript/controllers/protocol_layout_controller.js"

describe("ProtocolLayoutController", () => {
  let application

  // The server renders the layout of a game in progress: the result cells hidden, their fields disabled.
  const html = (checked = "in_progress") => `
    <form data-controller="protocol-layout">
      ${["in_progress", "peace_victory", "draw"].map((value) => `
        <input type="radio" name="game[result]" value="${value}" ${value === checked ? "checked" : ""}
               data-protocol-layout-target="result" data-action="change->protocol-layout#update">`).join("")}
      <table>
        <tr>
          <th>Seat</th>
          <th hidden data-protocol-layout-target="finished">Role</th>
        </tr>
        <tr>
          <td><input name="participations[1][player_name]" value="Anna"></td>
          <td hidden data-protocol-layout-target="finished">
            <select name="participations[1][role_code]" disabled><option value="don" selected>Don</option></select>
            <input type="hidden" name="participations[1][first_shoot]" value="0" disabled>
            <input type="checkbox" name="participations[1][first_shoot]" value="1" disabled>
            <input type="checkbox" class="read-only" checked disabled>
          </td>
        </tr>
      </table>
    </form>
  `

  const finishedCells = () => Array.from(document.querySelectorAll("[data-protocol-layout-target='finished']"))
  const hidden = () => finishedCells().map((cell) => cell.hidden)
  const namedFields = () => Array.from(document.querySelectorAll("td[data-protocol-layout-target='finished'] [name]"))
  const disabled = () => namedFields().map((field) => field.disabled)
  const readOnly = () => document.querySelector(".read-only")
  const player = () => document.querySelector("[name='participations[1][player_name]']")

  const start = async (checked) => {
    document.body.innerHTML = html(checked)
    application = Application.start()
    application.register("protocol-layout", ProtocolLayoutController)
    await Promise.resolve()
  }

  const choose = async (value) => {
    const radio = document.querySelector(`input[name='game[result]'][value='${value}']`)
    radio.checked = true
    radio.dispatchEvent(new Event("change", { bubbles: true }))
    await Promise.resolve()
  }

  afterEach(() => {
    teardown(application)
  })

  describe("when a game in progress connects", () => {
    beforeEach(async () => start("in_progress"))

    it("keeps the result cells hidden", () => {
      expect(hidden()).toEqual([true, true])
    })

    it("keeps their fields disabled", () => {
      expect(disabled()).toEqual([true, true, true])
    })
  })

  describe("when a game with no result connects", () => {
    beforeEach(async () => start(null))

    it("shows the reduced layout", () => {
      expect([hidden(), disabled()]).toEqual([[true, true], [true, true, true]])
    })
  })

  describe("when a result is chosen", () => {
    beforeEach(async () => {
      await start("in_progress")
      await choose("peace_victory")
    })

    it("shows the result cells", () => {
      expect(hidden()).toEqual([false, false])
    })

    it("enables their fields", () => {
      expect(disabled()).toEqual([false, false, false])
    })

    // A box without a name shows the journal's mark: the form never posts it.
    it("leaves a read-only box disabled", () => {
      expect(readOnly().disabled).toBe(true)
    })

    it("keeps what was entered", () => {
      expect([player().value, document.querySelector("select").value]).toEqual(["Anna", "don"])
    })
  })

  describe("when the game goes back in progress", () => {
    beforeEach(async () => {
      await start("draw")
      await choose("in_progress")
    })

    it("hides the result cells", () => {
      expect(hidden()).toEqual([true, true])
    })

    it("disables their fields, so they are not posted", () => {
      expect(disabled()).toEqual([true, true, true])
    })

    it("keeps the player field enabled", () => {
      expect(player().disabled).toBe(false)
    })

    it("keeps what was entered", () => {
      expect(document.querySelector("select").value).toEqual("don")
    })
  })

  describe("when a finished game connects", () => {
    beforeEach(async () => start("draw"))

    it("shows the full table", () => {
      expect([hidden(), disabled()]).toEqual([[false, false], [false, false, false]])
    })
  })
})
