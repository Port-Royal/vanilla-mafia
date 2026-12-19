import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"
import SingleChoiceController from "../../../app/javascript/controllers/single_choice_controller.js"

describe("SingleChoiceController", () => {
  let application
  let changes

  const html = `
    <div data-controller="single-choice">
      ${[1, 2, 3].map((seat) => `
        <input type="checkbox" id="box-${seat}" ${seat === 2 ? "checked" : ""}
               data-single-choice-target="choice" data-action="change->single-choice#pick">`).join("")}
    </div>
  `

  const box = (seat) => document.getElementById(`box-${seat}`)
  const marked = () => [1, 2, 3].filter((seat) => box(seat).checked)
  const click = async (seat) => {
    box(seat).checked = !box(seat).checked
    box(seat).dispatchEvent(new Event("change", { bubbles: true }))
    await Promise.resolve()
  }

  beforeEach(async () => {
    document.body.innerHTML = html
    application = Application.start()
    application.register("single-choice", SingleChoiceController)
    changes = vi.fn()
    document.body.addEventListener("change", changes)
    await Promise.resolve()
  })

  afterEach(() => {
    document.body.removeEventListener("change", changes)
    teardown(application)
  })

  describe("when another box is marked", () => {
    beforeEach(async () => click(3))

    it("takes the mark off the others", () => {
      expect(marked()).toEqual([3])
    })

    // The server moves the mark when it saves the marked box, so unmarking the others is not saved separately.
    it("sends no change for the unmarked boxes", () => {
      expect(changes).toHaveBeenCalledTimes(1)
    })
  })

  describe("when the marked box is unmarked", () => {
    beforeEach(async () => click(2))

    it("leaves every box unmarked", () => {
      expect(marked()).toEqual([])
    })
  })

  // A game saved before the form kept one mark may have two; unmarking one leaves the other to the judge.
  describe("when one of two marked boxes is unmarked", () => {
    beforeEach(async () => {
      box(3).checked = true
      await click(2)
    })

    it("leaves the other marked", () => {
      expect(marked()).toEqual([3])
    })
  })
})
