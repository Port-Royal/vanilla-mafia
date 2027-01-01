// What the overlay's phase and timer plate shows for the host state MafHost last reported. The server sends a state on
// every change and a heartbeat every 30 s, never per tick: the overlay counts a running timer down on its own clock
// from when the server received the state, and drops a state it has not heard again for 90 s.
// Contract: "Host state" in docs/superpowers/specs/2026-12-02-mafhost-api-design.md

export const STALE_AFTER_MS = 90000
export const LOW_TIME_MS = 10000

// m:ss, a started second counting as a whole one, so the clock shows 0:00 only when the time is up.
export function formatClock(ms) {
  const seconds = Math.ceil(ms / 1000)
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`
}

// The phase of the state, while it is fresh: null without a state or once it went stale.
export function freshHostPhase(state, elapsedMs) {
  return state && state.phase && elapsedMs <= STALE_AFTER_MS ? state.phase : null
}

// `elapsedMs`: how long ago the state was received. `labels`: the phase and timer mode names; a mode without one
// (a custom timer) leaves the label at the phase. Null when the plate is hidden.
export function hostStateView(state, elapsedMs, labels) {
  if (!freshHostPhase(state, elapsedMs)) return null

  const phase = Object.hasOwn(labels.phases, state.phase) ? labels.phases[state.phase] : ""
  const speakerSeat = state.phase === "day" && state.speaker_seat ? state.speaker_seat : null
  const timer = state.timer
  if (!timer) return { label: phase, timer: false, speakerSeat }

  const mode = Object.hasOwn(labels.modes, timer.mode) ? labels.modes[timer.mode] : null
  const remaining = timer.running ? Math.max(0, timer.remaining_ms - elapsedMs) : timer.remaining_ms
  return {
    label: mode ? `${phase} · ${mode}` : phase,
    timer: true,
    clock: formatClock(remaining),
    progress: remaining / timer.total_ms,
    low: remaining <= LOW_TIME_MS,
    running: timer.running,
    speakerSeat
  }
}
