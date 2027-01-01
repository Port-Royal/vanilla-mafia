import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { teardown } from "../support/stimulus.js"
import TimeZoneController, { reloadForTimeZone } from "../../../app/javascript/controllers/time_zone_controller.js"

describe("TimeZoneController", () => {
  let application
  let reload

  const clearCookies = () => {
    for (const name of ["tz", "locale"]) document.cookie = `${name}=; expires=Thu, 01 Jan 1970 00:00:00 GMT; path=/`
  }
  const stubZone = (timeZone) => {
    vi.spyOn(Intl, "DateTimeFormat").mockImplementation(function () { return { resolvedOptions: () => ({ timeZone }) } })
  }

  beforeEach(() => {
    clearCookies()
    reload = vi.fn()
    vi.stubGlobal("location", { reload })
    stubZone("Europe/Moscow")
  })

  afterEach(() => {
    vi.restoreAllMocks()
    clearCookies()
    vi.unstubAllGlobals()
  })

  describe("reloadForTimeZone", () => {
    it("tells the page is reloading", () => {
      expect(reloadForTimeZone()).toBe(true)
    })

    it("stores the encoded zone and reloads", () => {
      reloadForTimeZone()

      expect(document.cookie).toBe("tz=Europe%2FMoscow")
      expect(reload).toHaveBeenCalledOnce()
    })

    it("keeps the zone for a year", () => {
      vi.spyOn(Date, "now").mockReturnValue(Date.UTC(2026, 0, 1))
      const store = vi.spyOn(document, "cookie", "set")
      reloadForTimeZone()

      expect(store).toHaveBeenCalledExactlyOnceWith(
        "tz=Europe%2FMoscow; expires=Fri, 01 Jan 2027 00:00:00 GMT; path=/; SameSite=Lax"
      )
    })

    it("finds the stored zone among other cookies", () => {
      document.cookie = "locale=ru; path=/"
      document.cookie = "tz=UTC; path=/"

      expect(reloadForTimeZone()).toBe(false)
      expect(document.cookie.split("; ").sort()).toEqual(["locale=ru", "tz=UTC"])
    })

    it("keeps the page when the zone is stored already", () => {
      document.cookie = "tz=UTC; path=/"

      expect(reloadForTimeZone()).toBe(false)
      expect(document.cookie).toBe("tz=UTC")
      expect(reload).not.toHaveBeenCalled()
    })

    it("keeps the page when the browser does not tell its zone", () => {
      stubZone(undefined)

      expect(reloadForTimeZone()).toBe(false)
      expect(document.cookie).toBe("")
      expect(reload).not.toHaveBeenCalled()
    })
  })

  // A browser that blocks cookies ignores the assignment: reloading would find no zone again, without end.
  describe("when the browser refuses cookies", () => {
    beforeEach(() => { vi.spyOn(document, "cookie", "set").mockImplementation(() => {}) })

    it("keeps the page", () => {
      expect(reloadForTimeZone()).toBe(false)
      expect(reload).not.toHaveBeenCalled()
    })
  })

  // A Turbo visit brings in a new body without running controllers/index.js again.
  describe("when connected", () => {
    beforeEach(async () => {
      document.body.innerHTML = '<div data-controller="time-zone"></div>'
      application = Application.start()
      application.register("time-zone", TimeZoneController)
      await Promise.resolve()
    })

    afterEach(() => { teardown(application) })

    it("reloads for the zone", () => {
      expect(reload).toHaveBeenCalledOnce()
    })
  })
})
