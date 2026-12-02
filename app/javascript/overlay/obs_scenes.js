// Switches the OBS program scene to follow the game phase. OBS injects window.obsstudio into a
// Browser Source; switching needs its Page permissions at "Advanced access to OBS" or higher.
// The mapping from phase to scene name is a plain object, so it can come from anywhere: today the
// overlay URL, later perhaps a per-table setting.

export const DEFAULT_SCENES = {
  start: "Начало игры",
  deal: "Раздача",
  day: "День",
  voting: "Голосование",
  night: "Ночь",
  finished: "Итоги"
}

// The Browser Source control levels run from 0 (no access) to 5 (full access); 4 is "Advanced access to OBS".
const ADVANCED_ACCESS = 4
const SCENE_PARAM = "scene_"

// The scene per phase the overlay URL asks for: ?obs_scenes=1 for the defaults, ?scene_night=Ночь
// to rename one, an empty name to leave that phase alone. Null when the URL does not opt in.
export function sceneMapping(search) {
  const params = new URLSearchParams(search)
  const renamed = [...params.keys()].some((key) => key.startsWith(SCENE_PARAM))
  if (params.get("obs_scenes") !== "1" && !renamed) return null

  return Object.fromEntries(Object.entries(DEFAULT_SCENES).map(([phase, scene]) => {
    const key = SCENE_PARAM + phase
    return [phase, params.has(key) ? params.get(key) : scene]
  }))
}

// The last phase seen, kept across reloads: OBS can reload a source each time its scene is shown,
// and a reload must not undo the operator's manual switch. Blocked storage just forgets.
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

  // Only a change of phase switches, so the operator's own switch holds until the next one.
  show(phase) {
    if (phase === this.phase) return
    this.phase = phase
    this.memory.write(phase)

    const scene = Object.hasOwn(this.mapping, phase) ? this.mapping[phase] : ""
    if (scene !== "") this.switchTo(scene)
  }

  switchTo(scene) {
    const obs = this.obs
    if (!obs || typeof obs.getControlLevel !== "function") return

    obs.getControlLevel((level) => {
      if (level < ADVANCED_ACCESS) return
      obs.getScenes((scenes) => {
        if (scenes.includes(scene)) obs.setCurrentScene(scene)
      })
    })
  }
}
