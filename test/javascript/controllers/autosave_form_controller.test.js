import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { stopApplication, teardown } from "../support/stimulus.js"
import AutosaveFormController from "../../../app/javascript/controllers/autosave_form_controller.js"

describe("AutosaveFormController", () => {
  let application
  let form
  let controller

  const mount = async (attributes = "") => {
    document.body.innerHTML = `<form data-controller="autosave-form" ${attributes}><input name="note"></form>`
    form = document.querySelector("form")
    form.requestSubmit = vi.fn()
    application = Application.start()
    application.register("autosave-form", AutosaveFormController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(form, "autosave-form")
  }

  beforeEach(() => {
    vi.useFakeTimers()
  })

  afterEach(() => {
    teardown(application)
    vi.useRealTimers()
  })

  describe("when connected", () => {
    beforeEach(async () => { await mount() })

    it("marks the form as connected", () => {
      expect(form.dataset.autosaveFormConnected).toBe("true")
    })

    it("submits the form at once", () => {
      controller.submit()

      expect(form.requestSubmit).toHaveBeenCalledOnce()
    })

    it("does not submit a later save before the delay", () => {
      controller.submitLater()
      vi.advanceTimersByTime(599)

      expect(form.requestSubmit).not.toHaveBeenCalled()
    })

    it("submits a later save after the default delay", () => {
      controller.submitLater()
      vi.advanceTimersByTime(600)

      expect(form.requestSubmit).toHaveBeenCalledOnce()
    })

    it("submits once when changes come faster than the delay", () => {
      controller.submitLater()
      vi.advanceTimersByTime(300)
      controller.submitLater()
      vi.advanceTimersByTime(600)

      expect(form.requestSubmit).toHaveBeenCalledOnce()
    })

    it("drops a pending later save on an immediate submit", () => {
      controller.submitLater()
      controller.submit()
      vi.advanceTimersByTime(600)

      expect(form.requestSubmit).toHaveBeenCalledOnce()
    })
  })

  describe("with a custom delay", () => {
    beforeEach(async () => { await mount('data-autosave-form-delay-value="100"') })

    it("submits a later save after that delay", () => {
      controller.submitLater()
      vi.advanceTimersByTime(100)

      expect(form.requestSubmit).toHaveBeenCalledOnce()
    })
  })

  describe("when disconnected", () => {
    beforeEach(async () => {
      await mount()
      controller.submitLater()
      stopApplication(application)
    })

    it("removes the connected mark", () => {
      expect(form.dataset.autosaveFormConnected).toBeUndefined()
    })

    it("drops a pending later save", () => {
      vi.advanceTimersByTime(600)

      expect(form.requestSubmit).not.toHaveBeenCalled()
    })
  })
})
