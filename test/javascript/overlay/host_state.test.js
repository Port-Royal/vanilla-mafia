import { describe, expect, it } from "vitest"
import { LOW_TIME_MS, STALE_AFTER_MS, formatClock, freshHostPhase, hostStateView } from "overlay/host_state"

const labels = {
  phases: { deal: "Раздача", day: "День", night: "Ночь", pause: "Техническая пауза" },
  modes: { speech: "Речь", defence: "Оправдание", leaving: "Прощальная речь", deal: "Договорка" }
}
const timer = (overrides = {}) => ({ mode: "speech", remaining_ms: 42000, total_ms: 60000, running: true, ...overrides })
const state = (overrides = {}) => ({ phase: "day", timer: timer(), speaker_seat: 7, ...overrides })

describe("formatClock", () => {
  it.each([
    [42000, "0:42"],
    [41001, "0:42"],
    [41000, "0:41"],
    [90000, "1:30"],
    [61000, "1:01"],
    [600000, "10:00"],
    [0, "0:00"]
  ])("shows %i ms as %s, rounding a started second up", (ms, clock) => {
    expect(formatClock(ms)).toBe(clock)
  })
})

describe("freshHostPhase", () => {
  it("is the phase of the state", () => {
    expect(freshHostPhase(state({ phase: "pause" }), 0)).toBe("pause")
  })

  it("holds up to ninety seconds", () => {
    expect(freshHostPhase(state(), STALE_AFTER_MS)).toBe("day")
  })

  it("is gone once the state is older", () => {
    expect(freshHostPhase(state(), STALE_AFTER_MS + 1)).toBeNull()
  })

  it("is gone without a state", () => {
    expect(freshHostPhase(null, 0)).toBeNull()
  })

  it("is gone for a state without a phase", () => {
    expect(freshHostPhase({}, 0)).toBeNull()
  })
})

describe("hostStateView", () => {
  it("states the thresholds of the contract", () => {
    expect([STALE_AFTER_MS, LOW_TIME_MS]).toEqual([90000, 10000])
  })

  it("is hidden without a state", () => {
    expect(hostStateView(null, 0, labels)).toBeNull()
  })

  it("is hidden for a state without a phase", () => {
    expect(hostStateView({}, 0, labels)).toBeNull()
  })

  it("shows the phase and the mode with the time left", () => {
    expect(hostStateView(state(), 0, labels)).toEqual({
      label: "День · Речь", timer: true, clock: "0:42", progress: 0.7, low: false, running: true, speakerSeat: 7
    })
  })

  it("counts a running timer down by the time since it was received", () => {
    expect(hostStateView(state(), 2500, labels)).toMatchObject({ clock: "0:40", progress: 39500 / 60000 })
  })

  it("stops a running timer at zero", () => {
    expect(hostStateView(state(), 50000, labels)).toMatchObject({ clock: "0:00", progress: 0, low: true })
  })

  it("keeps a stopped timer where it is", () => {
    expect(hostStateView(state({ timer: timer({ running: false }) }), 5000, labels)).toMatchObject({ clock: "0:42", running: false })
  })

  it("turns low at ten seconds left", () => {
    expect(hostStateView(state({ timer: timer({ remaining_ms: 10000 }) }), 0, labels).low).toBe(true)
  })

  it("is not low just above ten seconds", () => {
    expect(hostStateView(state({ timer: timer({ remaining_ms: 10001 }) }), 0, labels).low).toBe(false)
  })

  it("shows the phase alone without a timer", () => {
    expect(hostStateView(state({ phase: "night", timer: null }), 0, labels)).toEqual({ label: "Ночь", timer: false, speakerSeat: null })
  })

  it("leaves an unknown mode out of the label", () => {
    expect(hostStateView(state({ timer: timer({ mode: "custom" }) }), 0, labels).label).toBe("День")
  })

  it("does not take a mode from the object's prototype", () => {
    expect(hostStateView(state({ timer: timer({ mode: "toString" }) }), 0, labels).label).toBe("День")
  })

  it("names the technical pause", () => {
    expect(hostStateView(state({ phase: "pause", timer: timer({ mode: "pause", running: false }) }), 0, labels).label).toBe("Техническая пауза")
  })

  it("shows no label for an unknown phase", () => {
    expect(hostStateView(state({ phase: "lunch", timer: null }), 0, labels).label).toBe("")
  })

  it("names the speaker only in the day", () => {
    expect(hostStateView(state({ phase: "night" }), 0, labels).speakerSeat).toBeNull()
  })

  it("names no speaker when the state has none", () => {
    expect(hostStateView(state({ speaker_seat: null }), 0, labels).speakerSeat).toBeNull()
  })

  it("is still shown at ninety seconds", () => {
    expect(hostStateView(state({ timer: timer({ running: false }) }), STALE_AFTER_MS, labels)).not.toBeNull()
  })

  it("is hidden once the state is older than ninety seconds", () => {
    expect(hostStateView(state(), STALE_AFTER_MS + 1, labels)).toBeNull()
  })
})
