import { rememberedPhase } from "overlay/obs_scenes"

// Reloads an overlay whose server state moved on between drawing the page and its first subscription. `drawn` names the
// state the page was drawn with, `current` the one the server has now.
//
// Never a reload loop: the state is remembered across the reload, and a page drawn with the same state again (an old
// copy from a cache, say) stays as it is. Without storage to remember it in, the page does not reload.
export function catchUp({ key, drawn, current, reload }) {
  const reloadedFrom = rememberedPhase(`overlay-reloaded-from:${key}`, () => window.sessionStorage)
  if (current === drawn) return reloadedFrom.forget()
  if (reloadedFrom.read() === drawn) return

  reloadedFrom.write(drawn)
  if (reloadedFrom.read() === drawn) reload()
}
