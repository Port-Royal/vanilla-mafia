import { beforeEach, describe, expect, it, vi } from "vitest"
import { ObsSceneSwitcher, rememberedPhase, sceneMapping } from "../../../app/javascript/overlay/obs_scenes.js"

const ADVANCED_ACCESS = 4
const SCENES = { day: "День", voting: "Голосование", night: "Ночь" }
const WITH_PAUSE = { ...SCENES, pause: "Пауза" }

const CAMERA = "Камера"

// OBS hands getCurrentScene a scene object; the switcher sets scenes by name, so the current one follows them.
function fakeObs({ level = ADVANCED_ACCESS, scenes = [...Object.values(WITH_PAUSE), CAMERA], current = CAMERA } = {}) {
  let program = current
  return {
    getControlLevel: vi.fn((callback) => callback(level)),
    getScenes: vi.fn((callback) => callback(scenes)),
    getCurrentScene: vi.fn((callback) => callback({ name: program, width: 1920, height: 1080 })),
    setCurrentScene: vi.fn((name) => { program = name })
  }
}

function fakeMemory(value = null) {
  let stored = value
  return {
    read: vi.fn(() => stored),
    write: vi.fn((next) => { stored = next }),
    forget: vi.fn(() => { stored = null })
  }
}

let sceneBeforePause

beforeEach(() => {
  sceneBeforePause = fakeMemory()
})

describe("sceneMapping", () => {
  it("is off without any scene parameter", () => {
    expect(sceneMapping("?foo=1")).toBeNull()
  })

  it("is off for an empty query", () => {
    expect(sceneMapping("")).toBeNull()
  })

  it("has no built-in scene names to turn on", () => {
    expect(sceneMapping("?obs_scenes=1")).toBeNull()
  })

  it("takes the technical pause like a phase", () => {
    expect(sceneMapping("?scene_pause=Пауза")).toEqual({ pause: "Пауза" })
  })

  it("is off when every scene name is empty", () => {
    expect(sceneMapping("?scene_voting=&scene_night=")).toBeNull()
  })

  it("ignores parameters that only contain scene_", () => {
    expect(sceneMapping("?my_scene_night=X")).toBeNull()
  })

  it("switches only the phases the URL names", () => {
    expect(sceneMapping("?scene_night=Night%20cam&scene_day=%D0%94%D0%B5%D0%BD%D1%8C")).toEqual({ night: "Night cam", day: "День" })
  })

  it("leaves out a phase with an empty name", () => {
    expect(sceneMapping("?scene_night=Ночь&scene_voting=")).toEqual({ night: "Ночь" })
  })

  it("keeps the name exactly as given", () => {
    expect(sceneMapping("?scene_day=+Day+1+")).toEqual({ day: " Day 1 " })
  })
})

describe("rememberedPhase", () => {
  let storage

  beforeEach(() => {
    const items = {}
    storage = {
      getItem: vi.fn((key) => (Object.hasOwn(items, key) ? items[key] : null)),
      setItem: vi.fn((key, value) => { items[key] = value }),
      removeItem: vi.fn((key) => { delete items[key] })
    }
  })

  it("reads nothing before a write", () => {
    expect(rememberedPhase("game-1", () => storage).read()).toBeNull()
  })

  it("reads back what it wrote under its key", () => {
    rememberedPhase("game-1", () => storage).write("night")

    expect([storage.setItem.mock.calls[0], rememberedPhase("game-1", () => storage).read()]).toEqual([["game-1", "night"], "night"])
  })

  it("keeps keys apart", () => {
    rememberedPhase("game-1", () => storage).write("night")

    expect(rememberedPhase("game-2", () => storage).read()).toBeNull()
  })

  it("reads nothing when the storage is blocked", () => {
    expect(rememberedPhase("game-1", () => { throw new Error("blocked") }).read()).toBeNull()
  })

  it("forgets quietly when the storage is blocked", () => {
    expect(() => rememberedPhase("game-1", () => { throw new Error("blocked") }).write("night")).not.toThrow()
  })

  it("reads nothing after forgetting", () => {
    rememberedPhase("game-1", () => storage).write("night")
    rememberedPhase("game-1", () => storage).forget()

    expect(rememberedPhase("game-1", () => storage).read()).toBeNull()
  })

  it("forgets only its own key", () => {
    rememberedPhase("game-1", () => storage).write("night")
    rememberedPhase("game-2", () => storage).forget()

    expect(rememberedPhase("game-1", () => storage).read()).toBe("night")
  })

  it("does not throw on forgetting when the storage is blocked", () => {
    expect(() => rememberedPhase("game-1", () => { throw new Error("blocked") }).forget()).not.toThrow()
  })
})

describe("ObsSceneSwitcher", () => {
  let obs
  let memory
  let switcher

  beforeEach(() => {
    obs = fakeObs()
    memory = fakeMemory()
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
  })

  it("switches to the scene of the phase", () => {
    switcher.show("night")

    expect(obs.setCurrentScene.mock.calls).toEqual([["Ночь"]])
  })

  it("remembers the phase once switched", () => {
    switcher.show("night")

    expect(memory.write.mock.calls).toEqual([["night"]])
  })

  it("does not remember a phase without a name", () => {
    switcher.show("start")

    expect(memory.write).not.toHaveBeenCalled()
  })

  it("does not remember a phase outside OBS, so OBS still switches to it after a reload", () => {
    switcher = new ObsSceneSwitcher(SCENES, { obs: undefined, memory, sceneBeforePause })
    switcher.show("night")

    expect(memory.write).not.toHaveBeenCalled()
  })

  it("does not remember a phase refused below advanced access", () => {
    obs = fakeObs({ level: ADVANCED_ACCESS - 1 })
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
    switcher.show("night")

    expect(memory.write).not.toHaveBeenCalled()
  })

  it("does not remember a phase whose scene OBS does not have", () => {
    obs = fakeObs({ scenes: ["День"] })
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
    switcher.show("night")

    expect(memory.write).not.toHaveBeenCalled()
  })

  it("switches after a refused switch once the phase changes", () => {
    obs = fakeObs({ scenes: ["День"] })
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
    switcher.show("night")
    switcher.show("day")

    expect(obs.setCurrentScene.mock.calls).toEqual([["День"]])
  })

  it("does not switch again while the phase stays the same", () => {
    switcher.show("night")
    switcher.show("night")

    expect(obs.setCurrentScene).toHaveBeenCalledTimes(1)
  })

  it("switches on every change", () => {
    ["day", "voting", "night", "day"].forEach((phase) => switcher.show(phase))

    expect(obs.setCurrentScene.mock.calls.flat()).toEqual(["День", "Голосование", "Ночь", "День"])
  })

  it("does not switch to the phase it remembers from before a reload", () => {
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory: fakeMemory("day"), sceneBeforePause })
    switcher.show("day")

    expect(obs.setCurrentScene).not.toHaveBeenCalled()
  })

  it("switches when the phase moved on during a reload", () => {
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory: fakeMemory("day"), sceneBeforePause })
    switcher.show("night")

    expect(obs.setCurrentScene.mock.calls).toEqual([["Ночь"]])
  })

  it("leaves the scene alone for a phase without a name", () => {
    switcher = new ObsSceneSwitcher({ day: "День", night: "Ночь" }, { obs, memory, sceneBeforePause })
    switcher.show("voting")

    expect([obs.getControlLevel.mock.calls.length, obs.setCurrentScene.mock.calls.length]).toEqual([0, 0])
  })

  it("leaves the scene alone for an unknown phase", () => {
    switcher.show("lunch")

    expect(obs.getControlLevel).not.toHaveBeenCalled()
  })

  it("does nothing outside OBS", () => {
    switcher = new ObsSceneSwitcher(SCENES, { obs: undefined, memory, sceneBeforePause })

    expect(() => switcher.show("night")).not.toThrow()
  })

  it("does nothing in an OBS too old to tell its control level", () => {
    switcher = new ObsSceneSwitcher(SCENES, { obs: { setCurrentScene: vi.fn() }, memory, sceneBeforePause })

    expect(() => switcher.show("night")).not.toThrow()
  })

  it("does nothing below advanced access", () => {
    obs = fakeObs({ level: ADVANCED_ACCESS - 1 })
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
    switcher.show("night")

    expect([obs.getScenes.mock.calls.length, obs.setCurrentScene.mock.calls.length]).toEqual([0, 0])
  })

  it("switches with full access", () => {
    obs = fakeObs({ level: ADVANCED_ACCESS + 1 })
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
    switcher.show("night")

    expect(obs.setCurrentScene.mock.calls).toEqual([["Ночь"]])
  })

  it("skips a scene this OBS profile does not have", () => {
    obs = fakeObs({ scenes: ["День"] })
    switcher = new ObsSceneSwitcher(SCENES, { obs, memory, sceneBeforePause })
    switcher.show("night")

    expect(obs.setCurrentScene).not.toHaveBeenCalled()
  })
})

describe("ObsSceneSwitcher during a technical pause", () => {
  let obs
  let memory
  let switcher

  const scenes = () => obs.setCurrentScene.mock.calls.flat()

  beforeEach(() => {
    obs = fakeObs()
    memory = fakeMemory()
    switcher = new ObsSceneSwitcher(WITH_PAUSE, { obs, memory, sceneBeforePause })
    switcher.show("day")
  })

  it("switches to the pause scene while the host pauses", () => {
    switcher.show("day", "pause")

    expect(scenes()).toEqual(["День", "Пауза"])
  })

  it("remembers the pause once switched", () => {
    switcher.show("day", "pause")

    expect(memory.write.mock.calls.at(-1)).toEqual(["pause"])
  })

  it("does not switch again while the pause goes on", () => {
    switcher.show("day", "pause")
    switcher.show("day", "pause")

    expect(scenes()).toEqual(["День", "Пауза"])
  })

  it("keeps the pause scene when the journal moves on during the pause", () => {
    switcher.show("day", "pause")
    switcher.show("voting", "pause")

    expect(scenes()).toEqual(["День", "Пауза"])
  })

  it("goes back to the scene of the journal phase when the pause ends", () => {
    switcher.show("day", "pause")
    switcher.show("day", "day")

    expect(scenes()).toEqual(["День", "Пауза", "День"])
  })

  it("goes back to the journal phase reached during the pause", () => {
    switcher.show("day", "pause")
    switcher.show("voting", null)

    expect(scenes()).toEqual(["День", "Пауза", "Голосование"])
  })

  it("follows the journal for any other host phase", () => {
    switcher.show("voting", "night")

    expect(scenes()).toEqual(["День", "Голосование"])
  })

  it("leaves the scene alone during a pause the URL names no scene for", () => {
    switcher = new ObsSceneSwitcher(SCENES, { obs: fakeObs(), memory: fakeMemory(), sceneBeforePause })
    switcher.show("day")
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(switcher.obs.setCurrentScene.mock.calls.flat()).toEqual(["День"])
  })

  it("does not switch to the pause it remembers from before a reload", () => {
    switcher = new ObsSceneSwitcher(WITH_PAUSE, { obs, memory: fakeMemory("pause"), sceneBeforePause })
    switcher.show("day", "pause")

    expect(scenes()).toEqual(["День"])
  })
})

describe("ObsSceneSwitcher after a pause when the journal phase names no scene", () => {
  const PAUSE_ONLY = { pause: "Пауза", night: "Ночь" }
  let obs
  let memory
  let switcher

  const scenes = () => obs.setCurrentScene.mock.calls.flat()

  beforeEach(() => {
    obs = fakeObs()
    memory = fakeMemory()
    switcher = new ObsSceneSwitcher(PAUSE_ONLY, { obs, memory, sceneBeforePause })
    switcher.show("day")
  })

  it("remembers the scene the pause replaced", () => {
    switcher.show("day", "pause")

    expect(sceneBeforePause.read()).toBe(CAMERA)
  })

  it("switches back to the scene from before the pause", () => {
    switcher.show("day", "pause")
    switcher.show("day", "day")

    expect(scenes()).toEqual(["Пауза", CAMERA])
  })

  it("switches back when the pause just stops being fresh", () => {
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза", CAMERA])
  })

  it("switches back to the scene from before the pause in a journal phase reached during it", () => {
    switcher.show("day", "pause")
    switcher.show("voting", null)

    expect(scenes()).toEqual(["Пауза", CAMERA])
  })

  it("remembers the journal phase once switched back", () => {
    switcher.show("day", "pause")
    switcher.show("voting", null)

    expect(memory.read()).toBe("voting")
  })

  it("prefers the scene of a journal phase that names one", () => {
    switcher.show("day", "pause")
    switcher.show("night", null)

    expect(scenes()).toEqual(["Пауза", "Ночь"])
  })

  it("switches back only once", () => {
    switcher.show("day", "pause")
    switcher.show("day", "day")
    switcher.show("day", "day")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза", CAMERA])
  })

  it("does not switch back in later phases", () => {
    switcher.show("day", "pause")
    switcher.show("day", null)
    switcher.show("voting", null)

    expect(scenes()).toEqual(["Пауза", CAMERA])
  })

  it("switches back to the scene from before each pause", () => {
    switcher.show("day", "pause")
    switcher.show("day", null)
    obs.setCurrentScene("Голосование")
    switcher.show("voting", "pause")
    switcher.show("voting", null)

    expect(scenes()).toEqual(["Пауза", CAMERA, "Голосование", "Пауза", "Голосование"])
  })

  it("does not switch back to the pause scene when OBS was already on it", () => {
    obs = fakeObs({ current: "Пауза" })
    switcher = new ObsSceneSwitcher(PAUSE_ONLY, { obs, memory, sceneBeforePause })
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза"])
  })

  it("leaves the scene alone after the pause when OBS cannot tell the current scene", () => {
    obs = fakeObs()
    delete obs.getCurrentScene
    switcher = new ObsSceneSwitcher(PAUSE_ONLY, { obs, memory, sceneBeforePause })
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза"])
  })

  it("does not ask OBS anything after the pause when no scene was remembered", () => {
    obs.getCurrentScene = vi.fn((callback) => callback(null))
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(obs.getControlLevel).toHaveBeenCalledTimes(1)
  })

  it("leaves the scene alone after the pause when OBS gives no current scene", () => {
    obs.getCurrentScene = vi.fn((callback) => callback(null))
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза"])
  })

  it("does not keep a scene from an earlier pause when the next one could not be read", () => {
    switcher.show("day", "pause")
    switcher.show("night", null)
    obs.getCurrentScene = vi.fn((callback) => callback({}))
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза", "Ночь", "Пауза"])
  })

  it("does not keep a scene from an earlier pause when the next one was not switched to", () => {
    switcher.show("day", "pause")
    switcher.show("night", null)
    obs.getScenes = vi.fn((callback) => callback(["Ночь", CAMERA]))
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза", "Ночь"])
  })

  it("reads the current scene only with advanced access", () => {
    obs = fakeObs({ level: ADVANCED_ACCESS - 1 })
    switcher = new ObsSceneSwitcher(PAUSE_ONLY, { obs, memory, sceneBeforePause })
    switcher.show("day", "pause")

    expect(obs.getCurrentScene).not.toHaveBeenCalled()
  })

  it("leaves the scene alone after the pause when access dropped below advanced", () => {
    switcher.show("day", "pause")
    obs.getControlLevel = vi.fn((callback) => callback(ADVANCED_ACCESS - 1))
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза"])
  })

  it("leaves the scene alone after the pause when the scene from before it is gone", () => {
    switcher.show("day", "pause")
    obs.getScenes = vi.fn((callback) => callback(["Пауза"]))
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза"])
  })

  it("reads the current scene before switching to the pause", () => {
    switcher.show("day", "pause")

    expect(obs.getCurrentScene.mock.invocationCallOrder[0]).toBeLessThan(obs.setCurrentScene.mock.invocationCallOrder[0])
  })

  it("does not read the current scene for a phase", () => {
    switcher.show("night")

    expect(obs.getCurrentScene).not.toHaveBeenCalled()
  })

  it("switches back after a reload during the pause", () => {
    switcher.show("day", "pause")
    switcher = new ObsSceneSwitcher(PAUSE_ONLY, { obs, memory, sceneBeforePause })
    switcher.show("day", "pause")
    switcher.show("day", null)

    expect(scenes()).toEqual(["Пауза", CAMERA])
  })
})
