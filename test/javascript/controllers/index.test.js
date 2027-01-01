import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"

const application = { name: "application" }
const eagerLoadControllersFrom = vi.fn()

vi.mock("controllers/application", () => ({ application }))
vi.mock("@hotwired/stimulus-loading", () => ({ eagerLoadControllersFrom }))

describe("controllers/index", () => {
  let reload

  const clearZone = () => { document.cookie = "tz=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/" }

  const load = async (controllers) => {
    document.body.dataset.controller = controllers
    vi.resetModules()
    await import("../../../app/javascript/controllers/index.js")
  }

  beforeEach(() => {
    clearZone()
    reload = vi.fn()
    vi.stubGlobal("location", { reload })
  })

  afterEach(() => {
    clearZone()
    delete document.body.dataset.controller
    eagerLoadControllersFrom.mockClear()
    vi.unstubAllGlobals()
  })

  describe("on a first visit, with the time zone not known yet", () => {
    beforeEach(async () => { await load("menu time-zone") })

    it("reloads the page", () => {
      expect(reload).toHaveBeenCalledOnce()
    })

    it("connects no controller on the page about to go", () => {
      expect(eagerLoadControllersFrom).not.toHaveBeenCalled()
    })
  })

  describe("with the time zone known", () => {
    beforeEach(async () => {
      document.cookie = "tz=UTC; path=/"
      await load("time-zone")
    })

    it("keeps the page", () => {
      expect(reload).not.toHaveBeenCalled()
    })

    it("loads the controllers", () => {
      expect(eagerLoadControllersFrom).toHaveBeenCalledExactlyOnceWith("controllers", application)
    })
  })

  // The overlay and print layouts show no local times and must not reload on air.
  describe("on a page without the time zone controller", () => {
    beforeEach(async () => { await load("game-overlay") })

    it("keeps the page", () => {
      expect(reload).not.toHaveBeenCalled()
    })

    it("loads the controllers", () => {
      expect(eagerLoadControllersFrom).toHaveBeenCalledExactlyOnceWith("controllers", application)
    })
  })
})
