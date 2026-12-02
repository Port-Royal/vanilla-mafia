// Switches the OBS program scene to follow the game phase. OBS injects window.obsstudio into a
// Browser Source; switching needs its Page permissions at "Advanced access to OBS" or higher.
// The mapping from phase to scene name is a plain object, so it can come from anywhere: today the
// overlay URL, later perhaps a per-table setting.

// The Browser Source control levels run from 0 (no access) to 5 (full access); 4 is "Advanced access to OBS".
const ADVANCED_ACCESS = 4
const SCENE_PARAM = "scene_"
// The host phase that takes the scene from the journal phase while it lasts, ?scene_pause=Пауза.
const PAUSE = "pause"

// The scene per phase the overlay URL names, ?scene_night=Ночь, exactly as the scene is called in
// OBS. There are no built-in names: a phase without a name (or with an empty one) leaves the scene
// alone. Null when the URL names no scene at all. The phases are listed in GameProtocolEvent::Phase;
// the technical pause MafHost reports is named the same way.
export function sceneMapping(search) {
  const named = [...new URLSearchParams(search)]
    .filter(([key, scene]) => key.startsWith(SCENE_PARAM) && scene !== "")
    .map(([key, scene]) => [key.slice(SCENE_PARAM.length), scene])
  return named.length > 0 ? Object.fromEntries(named) : null
}

// The last phase switched to, kept across reloads: OBS can reload a source each time its scene is
// shown, and a reload must not undo the operator's manual switch. Blocked storage just forgets.
export function rememberedPhase(key, storage = () => window.localStorage) {
  return {
    read() {
      try {
        return storage().getItem(key)
      } catch {
        return null
      }
    },
    write(phase) {
      try {
        storage().setItem(key, phase)
      } catch {
        // Nothing to keep it in; the next reload may switch once more.
      }
    }
  }
}

export class ObsSceneSwitcher {
  constructor(mapping, { obs, memory }) {
    this.mapping = mapping
    this.obs = obs
    this.memory = memory
    this.phase = memory.read()
  }

  // `hostPhase`: the phase of a fresh host state, or null. A pause the URL names a scene for wins over the journal
  // phase; once it ends, the journal phase is shown again. Only a change of phase switches, so the operator's own
  // switch holds until the next one.
  show(journalPhase, hostPhase = null) {
    const phase = hostPhase === PAUSE && Object.hasOwn(this.mapping, PAUSE) ? PAUSE : journalPhase
    if (phase === this.phase) return
    this.phase = phase

    if (Object.hasOwn(this.mapping, phase)) this.switchTo(phase, this.mapping[phase])
  }

  // The phase is remembered only once OBS took the switch: after the operator raises the Page
  // permissions or adds the scene and refreshes the source, the same phase switches then.
  switchTo(phase, scene) {
    const obs = this.obs
    if (!obs || typeof obs.getControlLevel !== "function") return

    obs.getControlLevel((level) => {
      if (level < ADVANCED_ACCESS) return
      obs.getScenes((scenes) => {
        if (!scenes.includes(scene)) return
        obs.setCurrentScene(scene)
        this.memory.write(phase)
      })
    })
  }
}
