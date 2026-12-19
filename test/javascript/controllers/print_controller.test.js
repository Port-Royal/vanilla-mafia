import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"
import PrintController from "../../../app/javascript/controllers/print_controller.js"

describe("PrintController", () => {
  let application
  let print

  beforeEach(async () => {
    print = vi.spyOn(window, "print").mockImplementation(() => {})
    document.body.innerHTML = `<button data-controller="print" data-action="click->print#print">Печать</button>`
    application = Application.start()
    application.register("print", PrintController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
    vi.restoreAllMocks()
  })

  it("opens the print dialog on a click", () => {
    document.querySelector("button").click()

    expect(print).toHaveBeenCalledOnce()
  })

  it("does not print before the click", () => {
    expect(print).not.toHaveBeenCalled()
  })
})
