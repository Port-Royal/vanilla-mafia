// Reloads a broadcast scene once anything it shows has changed, so OBS needs no manual refresh. The scene asks the
// site for its table's state every few seconds and compares the version with the one it was served with. A sandboxed
// scene has no origin, so it polls plain JSON rather than holding a cable connection the site would refuse.
export const POLL_INTERVAL = 5000

export function startLiveReload({
  url,
  version,
  interval = POLL_INTERVAL,
  fetch = (...args) => globalThis.fetch(...args),
  reload = () => globalThis.location.reload(),
  every = (...args) => globalThis.setInterval(...args)
}) {
  let reloading = false

  const check = async () => {
    if (reloading) return
    try {
      const response = await fetch(url, { cache: "no-store" })
      if (!response.ok) return
      const state = await response.json()
      if (state.version === version) return
      reloading = true
      reload()
    } catch {
      // Offline or mid-deploy: keep the scene on screen and ask again next time.
    }
  }

  return every(check, interval)
}
