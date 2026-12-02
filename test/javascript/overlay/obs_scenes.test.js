import { beforeEach, describe, expect, it, vi } from "vitest"
import { DEFAULT_SCENES, ObsSceneSwitcher, rememberedPhase, sceneMapping } from "../../../app/javascript/overlay/obs_scenes.js"

const ADVANCED_ACCESS = 4

function fakeObs({ level = ADVANCED_ACCESS, scenes = Object.values(DEFAULT_SCENES) } = {}) {
  return {
    getControlLevel: vi.fn((callback) => callback(level)),
    getScenes: vi.fn((callback) => callback(scenes)),
    setCurrentScene: vi.fn()
  }
}

function fakeMemory(phase = null) {
  let stored = phase
  return { read: vi.fn(() => stored), write: vi.fn((value) => { stored = value }) }
}

describe("DEFAULT_SCENES", () => {
  it("names a scene for every phase", () => {
    expect(DEFAULT_SCENES).toEqual({
      start: "Начало игры", deal: "Раздача", day: "День", voting: "Голосование", night: "Ночь", finished: "Итоги"
    })
  })
})

describe("sceneMapping", () => {
  it("is off without any scene parameter", () => {
    expect(sceneMapping("?foo=1")).toBeNull()
  })

  it("is off for an empty query", () => {
    expect(sceneMapping("")).toBeNull()
  })

  it("is off when obs_scenes is not 1", () => {
    expect(sceneMapping("?obs_scenes=0")).toBeNull()
  })

  it("uses the default scenes with obs_scenes=1", () => {
    expect(sceneMapping("?obs_scenes=1")).toEqual(DEFAULT_SCENES)
  })

  it("turns on with any scene_ parameter and keeps the defaults for the rest", () => {
    expect(sceneMapping("?scene_night=Night%20cam")).toEqual({ ...DEFAULT_SCENES, night: "Night cam" })
  })

  it("keeps an empty name, which leaves that phase alone", () => {
    expect(sceneMapping("?scene_voting=").voting).toBe("")
  })

  it("ignores parameters that only contain scene_", () => {
    expect(sceneMapping("?my_scene_night=X")).toBeNull()
  })

  it("ignores scene parameters of unknown phases", () => {
    expect(sceneMapping("?scene_lunch=Lunch")).toEqual(DEFAULT_SCENES)
  })
})

describe("rememberedPhase", () => {
  let storage

  beforeEach(() => {
    const items = {}
    storage = {
      getItem: vi.fn((key) => (Object.hasOwn(items, key) ? items[key] : null)),
      setItem: vi.fn((key, value) => { items[key] = value })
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
})

describe("ObsSceneSwitcher", () => {
  let obs
  let memory
  let switcher

  beforeEach(() => {
    obs = fakeObs()
    memory = fakeMemory()
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs, memory })
  })

  it("switches to the scene of the phase", () => {
    switcher.show("night")

    expect(obs.setCurrentScene.mock.calls).toEqual([["Ночь"]])
  })

  it("remembers the phase", () => {
    switcher.show("night")

    expect(memory.write).toHaveBeenCalledWith("night")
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
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs, memory: fakeMemory("day") })
    switcher.show("day")

    expect(obs.setCurrentScene).not.toHaveBeenCalled()
  })

  it("switches when the phase moved on during a reload", () => {
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs, memory: fakeMemory("day") })
    switcher.show("night")

    expect(obs.setCurrentScene.mock.calls).toEqual([["Ночь"]])
  })

  it("leaves the scene alone for a phase with an empty name", () => {
    switcher = new ObsSceneSwitcher({ ...DEFAULT_SCENES, voting: "" }, { obs, memory })
    switcher.show("voting")

    expect([obs.getControlLevel.mock.calls.length, obs.setCurrentScene.mock.calls.length]).toEqual([0, 0])
  })

  it("leaves the scene alone for an unknown phase", () => {
    switcher.show("lunch")

    expect(obs.getControlLevel).not.toHaveBeenCalled()
  })

  it("does nothing outside OBS", () => {
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs: undefined, memory })

    expect(() => switcher.show("night")).not.toThrow()
  })

  it("does nothing in an OBS too old to tell its control level", () => {
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs: { setCurrentScene: vi.fn() }, memory })

    expect(() => switcher.show("night")).not.toThrow()
  })

  it("does nothing below advanced access", () => {
    obs = fakeObs({ level: ADVANCED_ACCESS - 1 })
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs, memory })
    switcher.show("night")

    expect([obs.getScenes.mock.calls.length, obs.setCurrentScene.mock.calls.length]).toEqual([0, 0])
  })

  it("switches with full access", () => {
    obs = fakeObs({ level: ADVANCED_ACCESS + 1 })
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs, memory })
    switcher.show("night")

    expect(obs.setCurrentScene.mock.calls).toEqual([["Ночь"]])
  })

  it("skips a scene this OBS profile does not have", () => {
    obs = fakeObs({ scenes: ["День"] })
    switcher = new ObsSceneSwitcher(DEFAULT_SCENES, { obs, memory })
    switcher.show("night")

    expect(obs.setCurrentScene).not.toHaveBeenCalled()
  })
})
