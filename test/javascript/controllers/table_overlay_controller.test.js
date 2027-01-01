import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"

const cable = vi.hoisted(() => ({ create: null, unsubscribe: null, perform: null, callbacks: null, params: null }))

vi.mock("@rails/actioncable", () => ({
  createConsumer: () => ({ subscriptions: { create: cable.create } })
}))

import TableOverlayController from "../../../app/javascript/controllers/table_overlay_controller.js"

describe("TableOverlayController", () => {
  let application
  let controller

  const mount = async (gameId, table = 2) => {
    document.body.innerHTML = `
      <div id="table-overlay"
           data-controller="table-overlay"
           data-table-overlay-table-value="${table}"
           data-table-overlay-game-id-value="${gameId}"></div>
    `
    application = Application.start()
    application.register("table-overlay", TableOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("table-overlay"), "table-overlay")
    controller.reload = vi.fn()
  }

  beforeEach(() => {
    window.sessionStorage.clear()
    cable.unsubscribe = vi.fn()
    cable.perform = vi.fn()
    cable.create = vi.fn((params, callbacks) => {
      cable.params = params
      cable.callbacks = callbacks
      return { unsubscribe: cable.unsubscribe, perform: cable.perform }
    })
  })

  afterEach(() => {
    teardown(application)
  })

  describe("with a game on screen", () => {
    beforeEach(async () => { await mount("7") })

    it("listens to its table", () => {
      expect(cable.params).toEqual({ channel: "TableOverlayChannel", table: 2 })
    })

    it("reloads when another game becomes current", () => {
      cable.callbacks.received({ game_id: 8 })

      expect(controller.reload).toHaveBeenCalledOnce()
    })

    it("stays when the same game is still current", () => {
      cable.callbacks.received({ game_id: 7 })

      expect(controller.reload).not.toHaveBeenCalled()
    })

    it("reloads when the table empties", () => {
      cable.callbacks.received({ game_id: null })

      expect(controller.reload).toHaveBeenCalledOnce()
    })

    it("stops listening when disconnected", async () => {
      document.getElementById("table-overlay").remove()
      await Promise.resolve()

      expect(cable.unsubscribe).toHaveBeenCalledOnce()
    })
  })

  describe("with an empty table", () => {
    beforeEach(async () => { await mount("") })

    it("stays when the table is still empty", () => {
      cable.callbacks.received({ game_id: null })

      expect(controller.reload).not.toHaveBeenCalled()
    })

    it("reloads when a game starts", () => {
      cable.callbacks.received({ game_id: 3 })

      expect(controller.reload).toHaveBeenCalledOnce()
    })
  })

  describe("subscription marker", () => {
    beforeEach(async () => { await mount("7") })

    it("is absent until the subscription is confirmed", () => {
      expect(document.getElementById("table-overlay").hasAttribute("data-subscribed")).toBe(false)
    })

    it("is set once the subscription is confirmed", () => {
      cable.callbacks.connected()

      expect(document.getElementById("table-overlay").dataset.subscribed).toBe("true")
    })

    it("is cleared when the connection drops", () => {
      cable.callbacks.connected()
      cable.callbacks.disconnected()

      expect(document.getElementById("table-overlay").hasAttribute("data-subscribed")).toBe(false)
    })

    it("is cleared when the controller disconnects", async () => {
      const element = document.getElementById("table-overlay")
      cable.callbacks.connected()
      element.removeAttribute("data-controller")
      await Promise.resolve()

      expect(element.hasAttribute("data-subscribed")).toBe(false)
    })
  })

  describe("when it subscribes for the first time", () => {
    beforeEach(async () => { await mount("7") })

    it("asks for the current game only once it is subscribed", () => {
      const askedBefore = cable.perform.mock.calls.length
      cable.callbacks.connected()

      expect([askedBefore, cable.perform.mock.calls]).toEqual([0, [["report_current"]]])
    })

    it("does not ask on a reconnect, which reloads anyway", () => {
      cable.callbacks.connected()
      cable.callbacks.connected()

      expect(cable.perform).toHaveBeenCalledOnce()
    })

    it("stays when the answer is the game on screen", () => {
      cable.callbacks.received({ game_id: 7, answer: true })

      expect(controller.reload).not.toHaveBeenCalled()
    })

    it("reloads when the answer is another game", () => {
      cable.callbacks.received({ game_id: 8, answer: true })

      expect(controller.reload).toHaveBeenCalledOnce()
    })
  })

  describe("when a reload after the answer drew the same game", () => {
    beforeEach(async () => {
      await mount("7")
      cable.callbacks.received({ game_id: 8, answer: true })
      teardown(application)
      await mount("7")
    })

    it("does not reload again on the same answer", () => {
      cable.callbacks.received({ game_id: 8, answer: true })

      expect(controller.reload).not.toHaveBeenCalled()
    })

    it("still reloads the overlay of another table", async () => {
      teardown(application)
      await mount("7", 3)
      cable.callbacks.received({ game_id: 8, answer: true })

      expect(controller.reload).toHaveBeenCalledOnce()
    })

    it("still follows an announcement", () => {
      cable.callbacks.received({ game_id: 8 })

      expect(controller.reload).toHaveBeenCalledOnce()
    })
  })

  describe("when the subscription is restored after a lost connection", () => {
    beforeEach(async () => { await mount("7") })

    it("reloads to catch a game that started meanwhile", () => {
      cable.callbacks.connected()
      cable.callbacks.connected()

      expect(controller.reload).toHaveBeenCalledOnce()
    })
  })
})
