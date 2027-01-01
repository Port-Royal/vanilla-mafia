import { beforeEach, describe, expect, it, vi } from "vitest"
import { catchUp } from "../../../app/javascript/overlay/catch_up.js"

describe("catchUp", () => {
  let reload

  const check = (drawn, current, key = "game:7") => catchUp({ key, drawn, current, reload })

  beforeEach(() => {
    vi.restoreAllMocks()
    window.sessionStorage.clear()
    reload = vi.fn()
  })

  it("leaves an up-to-date page alone", () => {
    check("a", "a")

    expect(reload).not.toHaveBeenCalled()
  })

  it("reloads a page that is behind", () => {
    check("a", "b")

    expect(reload).toHaveBeenCalledOnce()
  })

  it("does not reload again when the reload changed nothing", () => {
    check("a", "b")
    check("a", "c")

    expect(reload).toHaveBeenCalledOnce()
  })

  it("reloads again when the page got newer but is behind once more", () => {
    check("a", "b")
    check("b", "c")

    expect(reload).toHaveBeenCalledTimes(2)
  })

  it("starts over once the page was up to date", () => {
    check("a", "b")
    check("b", "b")
    check("a", "b")

    expect(reload).toHaveBeenCalledTimes(2)
  })

  it("keeps the pages of different games apart", () => {
    check("a", "b")
    check("a", "b", "game:8")

    expect(reload).toHaveBeenCalledTimes(2)
  })

  it("tells a page drawn with nothing from one not seen yet", () => {
    check("", "b")
    check("", "b")

    expect(reload).toHaveBeenCalledOnce()
  })

  it("does not reload when it could not remember it", () => {
    vi.spyOn(window, "sessionStorage", "get").mockImplementation(() => { throw new Error("blocked") })
    check("a", "b")

    expect(reload).not.toHaveBeenCalled()
  })
})
