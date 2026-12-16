import { afterEach, describe, expect, it, vi } from "vitest"
import { POLL_INTERVAL, startLiveReload } from "broadcast/live_reload"

const respond = (body, ok = true) => vi.fn().mockResolvedValue({ ok, json: () => Promise.resolve(body) })

// Starts the reloader with a fake timer and returns the check it scheduled, ready to run by hand.
const start = (options) => {
  const every = vi.fn(() => 7)
  const reload = vi.fn()
  const handle = startLiveReload({ url: "/broadcast/tables/1/state.json", version: "v1", every, reload, ...options })
  return { check: every.mock.calls[0][0], every, reload, handle }
}

describe("startLiveReload", () => {
  afterEach(() => {
    vi.unstubAllGlobals()
    vi.useRealTimers()
  })

  it("asks for the state every five seconds", () => {
    const { every, handle } = start({ fetch: respond({ version: "v1" }) })
    expect(POLL_INTERVAL).toBe(5000)
    expect(every).toHaveBeenCalledWith(expect.any(Function), 5000)
    expect(handle).toBe(7)
  })

  it("takes another interval", () => {
    const { every } = start({ fetch: respond({ version: "v1" }), interval: 1000 })
    expect(every).toHaveBeenCalledWith(expect.any(Function), 1000)
  })

  it("asks the state address past every cache", async () => {
    const fetch = respond({ version: "v1" })
    const { check } = start({ fetch })
    await check()
    expect(fetch).toHaveBeenCalledWith("/broadcast/tables/1/state.json", { cache: "no-store" })
  })

  it("keeps the scene while the version is the same", async () => {
    const { check, reload } = start({ fetch: respond({ version: "v1" }) })
    await check()
    expect(reload).not.toHaveBeenCalled()
  })

  it("reloads once the version changes", async () => {
    const { check, reload } = start({ fetch: respond({ version: "v2" }) })
    await check()
    expect(reload).toHaveBeenCalledTimes(1)
  })

  it("reloads only once while the reload is under way", async () => {
    const fetch = respond({ version: "v2" })
    const { check, reload } = start({ fetch })
    await check()
    await check()
    expect(reload).toHaveBeenCalledTimes(1)
    expect(fetch).toHaveBeenCalledTimes(1)
  })

  it("ignores an error answer", async () => {
    const fetch = respond({ version: "v2" }, false)
    const { check, reload } = start({ fetch })
    await check()
    expect(reload).not.toHaveBeenCalled()
  })

  it("keeps the scene when the site cannot be reached", async () => {
    const { check, reload } = start({ fetch: vi.fn().mockRejectedValue(new TypeError("offline")) })
    await expect(check()).resolves.toBeUndefined()
    expect(reload).not.toHaveBeenCalled()
  })

  it("keeps asking after the site could not be reached", async () => {
    const fetch = vi.fn().mockRejectedValueOnce(new TypeError("offline")).mockResolvedValue({ ok: true, json: () => Promise.resolve({ version: "v2" }) })
    const { check, reload } = start({ fetch })
    await check()
    await check()
    expect(reload).toHaveBeenCalledTimes(1)
  })

  describe("by default", () => {
    it("uses the page's fetch, timer and reload", async () => {
      vi.useFakeTimers()
      const fetch = respond({ version: "v2" })
      const reload = vi.fn()
      vi.stubGlobal("fetch", fetch)
      vi.stubGlobal("location", { reload })
      startLiveReload({ url: "/state.json", version: "v1" })
      await vi.advanceTimersByTimeAsync(4999)
      expect(fetch).not.toHaveBeenCalled()
      await vi.advanceTimersByTimeAsync(1)
      expect(fetch).toHaveBeenCalledWith("/state.json", { cache: "no-store" })
      expect(reload).toHaveBeenCalledTimes(1)
    })
  })
})
