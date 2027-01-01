import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { stopApplication, teardown } from "../support/stimulus.js"
import GameOverlayController from "../../../app/javascript/controllers/game_overlay_controller.js"

const cable = vi.hoisted(() => ({ params: null, callbacks: null, perform: vi.fn() }))

vi.mock("@rails/actioncable", () => ({
  createConsumer: () => ({
    subscriptions: {
      create: (params, callbacks) => {
        cable.params = params
        cable.callbacks = callbacks
        return { unsubscribe() {}, perform: cable.perform }
      }
    }
  })
}))

describe("GameOverlayController role hiding", () => {
  let application
  let controller

  const badge = (seat) => document.querySelector(`.badge[data-seat="${seat}"]`).textContent
  const colour = () => document.querySelector("[data-named-seat='2']").dataset.colour
  const canvas = () => document.getElementById("game-overlay")

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay"
           data-controller="game-overlay"
           data-game-overlay-role-badges-value='{"don":"Д"}'
           data-game-overlay-seat-roles-value='{"2":"don"}'
           data-game-overlay-best-move-colours-value='{"don":"black"}'>
        <div class="badge" data-game-overlay-target="roleBadge" data-seat="1">Д</div>
        <div class="badge" data-game-overlay-target="roleBadge" data-seat="2">Д</div>
        <div data-game-overlay-target="bestMove" data-seat="1">
          <span data-named-seat="2" data-colour="black">2</span>
        </div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(canvas(), "game-overlay")
  })

  afterEach(() => {
    teardown(application)
  })

  describe("when hide_roles turns on", () => {
    beforeEach(() => controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" }))

    it("hides via the canvas class", () => {
      expect(canvas().classList.contains("overlay-canvas--hide-roles")).toBe(true)
    })

    it("wipes every badge", () => {
      expect([badge(1), badge(2)]).toEqual(["", ""])
    })

    it("paints best move cells neutral", () => {
      expect(colour()).toBe("neutral")
    })

    it("forgets the roles for cells rendered later", () => {
      controller.renderBestMove(1, [2])

      expect(colour()).toBe("neutral")
    })
  })

  describe("when hide_roles turns off", () => {
    beforeEach(() => controller.handleUpdate({ scope: "game", field: "hide_roles", value: "0" }))

    it("keeps the known roles", () => {
      expect([badge(1), colour()]).toEqual(["Д", "black"])
    })

    it("removes the canvas class", () => {
      canvas().classList.add("overlay-canvas--hide-roles")
      controller.handleUpdate({ scope: "game", field: "hide_roles", value: "0" })

      expect(canvas().classList.contains("overlay-canvas--hide-roles")).toBe(false)
    })
  })

  describe("when another display setting turns on", () => {
    beforeEach(() => controller.handleUpdate({ scope: "game", field: "hide_game_info", value: "1" }))

    it("keeps the known roles", () => {
      expect([badge(1), colour()]).toEqual(["Д", "black"])
    })
  })

  describe("when a role comes while roles are hidden", () => {
    beforeEach(() => {
      controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" })
      controller.handleUpdate({ scope: "participation", seat: 2, field: "role_code", value: "don" })
    })

    it("shows neither the badge nor the colour", () => {
      expect([badge(2), colour()]).toEqual(["", "neutral"])
    })

    it("still takes the best move", () => {
      controller.handleUpdate({ scope: "participation", seat: 1, field: "best_move_seats", value: [7] })

      expect(document.querySelector("[data-named-seat]").textContent).toBe("7")
    })
  })

  describe("when roles are sent after hiding is lifted", () => {
    beforeEach(() => {
      controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" })
      controller.handleUpdate({ scope: "game", field: "hide_roles", value: "0" })
      controller.handleUpdate({ scope: "participation", seat: 2, field: "role_code", value: "don" })
    })

    it("restores the badge and the colour", () => {
      expect([badge(2), colour()]).toEqual(["Д", "black"])
    })
  })
})

describe("GameOverlayController player photo", () => {
  const DEFAULT_PHOTO = "/img/nophoto.jpg"
  let application
  let controller
  let loads

  const photo = (seat) => document.querySelector(`[data-game-overlay-target="photo"][data-seat="${seat}"]`)
  const shown = (seat) => [photo(seat).getAttribute("src"), photo(seat).alt]
  const seatPlayer = (seat, value, extra = {}) =>
    controller.handleUpdate({ scope: "participation", seat, field: "player_name", value, ...extra })

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-game-overlay-default-photo-value="${DEFAULT_PHOTO}">
        <img src="/photos/alice.jpg" alt="Алиса" data-game-overlay-target="photo" data-seat="1">
        <img src="/photos/boris.jpg" alt="Борис" data-game-overlay-target="photo" data-seat="2">
        <div class="status" data-game-overlay-target="status" data-seat="1"><svg></svg></div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
    loads = vi.spyOn(HTMLImageElement.prototype, "src", "set")
  })

  afterEach(() => {
    loads.mockRestore()
    teardown(application)
  })

  it("shows the photo of the seat's new player", () => {
    seatPlayer(1, " Вера ", { photo: "/photos/vera.jpg" })

    expect(shown(1)).toEqual(["/photos/vera.jpg", "Вера"])
  })

  it("leaves the other seats alone", () => {
    seatPlayer(1, "Вера", { photo: "/photos/vera.jpg" })

    expect(shown(2)).toEqual(["/photos/boris.jpg", "Борис"])
  })

  it("shows the default photo of a player without one", () => {
    seatPlayer(1, "Вера")

    expect(shown(1)).toEqual([DEFAULT_PHOTO, "Вера"])
  })

  it("shows the default photo on an emptied seat", () => {
    seatPlayer(1, "")

    expect(shown(1)).toEqual([DEFAULT_PHOTO, ""])
  })

  it("clears the rest of the tile only on an emptied seat", () => {
    const icons = () => document.querySelectorAll(".status svg").length
    seatPlayer(1, "Вера")
    const seated = icons()
    seatPlayer(1, "")

    expect([seated, icons()]).toEqual([1, 0])
  })

  // Setting the same address again would load the picture anew.
  it("does not load the photo again when only the name changes", () => {
    seatPlayer(1, "Алиса Новая", { photo: "/photos/alice.jpg" })

    expect([shown(1), loads.mock.calls.length]).toEqual([["/photos/alice.jpg", "Алиса Новая"], 0])
  })

  it("ignores a seat with no photo", () => {
    expect(() => seatPlayer(9, "Вера", { photo: "/photos/vera.jpg" })).not.toThrow()
  })
})

describe("GameOverlayController name fitting", () => {
  let application
  let controller

  // jsdom lays nothing out, so each name's text is 10px wide per character at its fitted size, in a
  // bar 110px wide with 10px of padding: ten characters fill it exactly, eleven need 0.9, and more
  // than sixteen cannot fit even at 0.6.
  let charWidth
  const fit = (seat) => nameOf(seat).style.getPropertyValue("--overlay-name-fit")
  const nameOf = (seat) => document.querySelector(`[data-game-overlay-target="playerName"][data-seat="${seat}"]`)
  const fitOf = (name) => Number(name.style.getPropertyValue("--overlay-name-fit") || 1)
  const layOut = (name) => {
    name.getBoundingClientRect = () => ({ width: 110 })
  }
  const start = async () => {
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  }

  beforeEach(async () => {
    charWidth = 10
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-action="resize@window->game-overlay#fitNames">
        <div style="padding: 0 3px 0 7px" data-game-overlay-target="playerName" data-seat="1">Кот</div>
        <div style="padding: 0 3px 0 7px" data-game-overlay-target="playerName" data-seat="2">Младшенький</div>
        <div style="padding: 0 3px 0 7px" data-game-overlay-target="playerName" data-seat="3">Десятьбукв</div>
        <div style="padding: 0 3px 0 7px" data-game-overlay-target="playerName" data-seat="4">Шестнадцатьбукв!</div>
        <div style="padding: 0 3px 0 7px" data-game-overlay-target="playerName" data-seat="5">Очень длинный никнейм игрока</div>
      </div>
    `
    document.querySelectorAll("[data-game-overlay-target='playerName']").forEach(layOut)
    Range.prototype.getBoundingClientRect = function () {
      return { width: this.startContainer.textContent.length * charWidth * fitOf(this.startContainer) }
    }
    await start()
  })

  afterEach(() => {
    teardown(application)
    delete document.fonts
    delete Range.prototype.getBoundingClientRect
  })

  it("leaves a name that fits at the base size", () => {
    expect(fit(1)).toBe("")
  })

  it("leaves a name that fills the bar exactly at the base size", () => {
    expect(fit(3)).toBe("")
  })

  it("shrinks a name a fraction of a pixel too wide", () => {
    charWidth = 10.01
    controller.fitNames()

    expect(fit(3)).toBe("0.95")
  })

  it("steps a long name down to the first size that fits", () => {
    expect(fit(2)).toBe("0.9")
  })

  it("shrinks a name that fits only at the minimum to the minimum", () => {
    expect(fit(4)).toBe("0.6")
  })

  it("stops at the minimum when the name does not fit even there", () => {
    expect(fit(5)).toBe("0.6")
  })

  it("connects in a browser without the font loading API", () => {
    expect(controller.subscription).toBeDefined()
  })

  describe("when a name changes live", () => {
    it("ignores a seat with no name bar", () => {
      expect(() => controller.handleUpdate({ scope: "participation", seat: 9, field: "player_name", value: "Кот" })).not.toThrow()
    })

    it("fits the longer name", () => {
      controller.handleUpdate({ scope: "participation", seat: 1, field: "player_name", value: "Младшенький" })

      expect(fit(1)).toBe("0.9")
    })

    it("brings a shorter name back to the base size", () => {
      controller.handleUpdate({ scope: "participation", seat: 2, field: "player_name", value: "Кот" })

      expect(fit(2)).toBe("")
    })

    it("leaves the other names alone", () => {
      nameOf(4).style.removeProperty("--overlay-name-fit")
      controller.handleUpdate({ scope: "participation", seat: 1, field: "player_name", value: "Младшенький" })

      expect(fit(4)).toBe("")
    })
  })

  describe("when the browser source is resized", () => {
    it("fits the names again", () => {
      charWidth = 5
      window.dispatchEvent(new Event("resize"))

      expect([fit(2), fit(4), fit(5)]).toEqual(["", "", "0.7"])
    })
  })

  describe("when the web font finishes loading", () => {
    it("fits the names again once it is ready", async () => {
      stopApplication(application)
      let fontsLoaded
      Object.defineProperty(document, "fonts", { configurable: true, value: { ready: new Promise((resolve) => { fontsLoaded = resolve }) } })
      await start()
      charWidth = 5
      fontsLoaded()
      await document.fonts.ready
      await Promise.resolve()

      expect(fit(2)).toBe("")
    })
  })
})

describe("GameOverlayController nominees", () => {
  let application
  let controller

  const cells = () => [...document.querySelectorAll("#overlay-nominees .overlay-night-cell")].map((cell) => [cell.textContent, cell.dataset.colour])
  const block = () => document.getElementById("overlay-nominees")

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-game-overlay-seat-roles-value='{"5":"mafia","3":"peace"}'>
        <div id="overlay-nominees" data-game-overlay-target="nominees" hidden>
          <span data-game-overlay-target="nomineesList"></span>
        </div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  })

  afterEach(() => {
    teardown(application)
  })

  it("lists the seats in order in their team's colour", () => {
    controller.handleUpdate({ scope: "nominees", seats: [5, 3] })

    expect(cells()).toEqual([["5", "black"], ["3", "red"]])
  })

  it("shows a seat with no known role in a neutral colour", () => {
    controller.handleUpdate({ scope: "nominees", seats: [9] })

    expect(cells()).toEqual([["9", "neutral"]])
  })

  it("shows a seat with a role outside the game's four in a neutral colour", () => {
    controller.handleUpdate({ scope: "participation", seat: 9, field: "role_code", value: "maf" })
    controller.handleUpdate({ scope: "nominees", seats: [9] })

    expect(cells()).toEqual([["9", "neutral"]])
  })

  it("shows the block", () => {
    controller.handleUpdate({ scope: "nominees", seats: [3] })

    expect(block().hidden).toBe(false)
  })

  it("hides the block when the list is empty", () => {
    controller.handleUpdate({ scope: "nominees", seats: [3] })
    controller.handleUpdate({ scope: "nominees", seats: [] })

    expect([block().hidden, cells()]).toEqual([true, []])
  })

  it("recolours a candidate when a role arrives", () => {
    controller.handleUpdate({ scope: "nominees", seats: [9] })
    controller.handleUpdate({ scope: "participation", seat: 9, field: "role_code", value: "don" })

    expect(cells()).toEqual([["9", "black"]])
  })

  it("turns the candidates neutral when roles are hidden", () => {
    controller.handleUpdate({ scope: "nominees", seats: [5, 3] })
    controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" })

    expect(cells()).toEqual([["5", "neutral"], ["3", "neutral"]])
  })

  it("starts from what the page rendered", async () => {
    stopApplication(application)
    document.getElementById("game-overlay").dataset.gameOverlayNomineesValue = "[3]"
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
    controller.handleUpdate({ scope: "participation", seat: 3, field: "role_code", value: "sheriff" })

    expect(cells()).toEqual([["3", "red"]])
  })
})

describe("GameOverlayController night block", () => {
  let application
  let controller

  const cells = (name) => [...document.querySelectorAll(`[data-row="${name}"] .overlay-night-cell`)].map((cell) => [cell.textContent, cell.dataset.colour, cell.dataset.mark ?? null])
  const numbers = () => [...document.querySelectorAll(".overlay-night-number")].map((node) => node.textContent)
  const row = (name) => document.querySelector(`[data-row="${name}"]`)
  const block = () => document.getElementById("overlay-night")

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-game-overlay-seat-roles-value='{"5":"peace","6":"mafia"}'>
        <div id="overlay-night" data-game-overlay-target="night" hidden>
          <div data-row="nights"><span data-game-overlay-target="nightNumbers"></span></div>
          <div data-row="shots" data-game-overlay-target="shotsRow"><span data-game-overlay-target="shotsCells"></span></div>
          <div data-row="don" data-game-overlay-target="donRow" hidden><span data-game-overlay-target="donCells"></span></div>
          <div data-row="sheriff" data-game-overlay-target="sheriffRow" hidden><span data-game-overlay-target="sheriffCells"></span></div>
        </div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  })

  afterEach(() => {
    teardown(application)
  })

  const checks = [{ night: 1, kind: "don", target_seat: 2, result: "sheriff" }, { night: 2, kind: "don", target_seat: null, result: null }, { night: 1, kind: "sheriff", target_seat: 4, result: "black" }]

  it("puts each shot in its night with the target's colour and a miss as a cross", () => {
    controller.handleUpdate({ scope: "shots", shots: [{ night: 1, target_seat: 5 }, { night: 2, target_seat: null }] })

    expect(cells("shots")).toEqual([["5", "red", null], ["×", "empty", null]])
  })

  it("numbers the nights", () => {
    controller.handleUpdate({ scope: "shots", shots: [{ night: 2, target_seat: 5 }] })

    expect(numbers()).toEqual(["1", "2"])
  })

  it("keeps the rows aligned by night", () => {
    controller.handleUpdate({ scope: "shots", shots: [{ night: 2, target_seat: 5 }] })

    expect(cells("shots")).toEqual([["", "none", null], ["5", "red", null]])
  })

  it("splits the checks into the don's row and the sheriff's row", () => {
    controller.handleUpdate({ scope: "checks", checks })

    expect([cells("don"), cells("sheriff")]).toEqual([
      [["2", "red", "sheriff"], ["×", "empty", null]],
      [["4", "black", null], ["", "none", null]]
    ])
  })

  it("shows a don's check that is not the sheriff in the target's colour", () => {
    controller.handleUpdate({ scope: "checks", checks: [{ night: 1, kind: "don", target_seat: 5, result: "not_sheriff" }] })

    expect(cells("don")).toEqual([["5", "red", null]])
  })

  it("shows the don checking his own mafia in black", () => {
    controller.handleUpdate({ scope: "checks", checks: [{ night: 1, kind: "don", target_seat: 6, result: "not_sheriff" }] })

    expect(cells("don")).toEqual([["6", "black", null]])
  })

  it("falls back to a neutral colour when the target's role is unknown", () => {
    controller.handleUpdate({ scope: "checks", checks: [{ night: 1, kind: "don", target_seat: 3, result: "not_sheriff" }] })

    expect(cells("don")).toEqual([["3", "neutral", null]])
  })

  it("shows the check rows only with checks", () => {
    controller.handleUpdate({ scope: "checks", checks })

    expect([row("don").hidden, row("sheriff").hidden, block().hidden]).toEqual([false, false, false])
  })

  it("hides the block with nothing recorded", () => {
    controller.handleUpdate({ scope: "checks", checks })
    controller.handleUpdate({ scope: "checks", checks: [] })

    expect([row("don").hidden, block().hidden]).toEqual([true, true])
  })

  it("keeps the shots when roles are hidden and drops the checks", () => {
    controller.handleUpdate({ scope: "shots", shots: [{ night: 1, target_seat: 5 }] })
    controller.handleUpdate({ scope: "checks", checks })
    controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" })

    expect([cells("shots"), cells("don"), row("sheriff").hidden, block().hidden]).toEqual([[["5", "neutral", null]], [], true, false])
  })

  it("starts from what the page rendered", async () => {
    stopApplication(application)
    document.getElementById("game-overlay").dataset.gameOverlayShotsValue = JSON.stringify([{ night: 1, target_seat: 5 }])
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
    controller.handleUpdate({ scope: "checks", checks: [{ night: 2, kind: "sheriff", target_seat: 4, result: "red" }] })

    expect(cells("shots")).toEqual([["5", "red", null], ["", "none", null]])
  })

  describe("when a role changes", () => {
    beforeEach(() => {
      controller.handleUpdate({ scope: "shots", shots: [{ night: 1, target_seat: 5 }] })
      controller.handleUpdate({ scope: "checks", checks: [{ night: 1, kind: "don", target_seat: 5, result: "not_sheriff" }] })
      controller.handleUpdate({ scope: "participation", seat: 5, field: "role_code", value: "mafia" })
    })

    it("recolours the shots and the don's checks naming the seat", () => {
      expect([cells("shots"), cells("don")]).toEqual([[["5", "black", null]], [["5", "black", null]]])
    })

    it("turns them neutral once the seat is emptied", () => {
      controller.handleUpdate({ scope: "participation", seat: 5, field: "player_name", value: "" })

      expect([cells("shots"), cells("don")]).toEqual([[["5", "neutral", null]], [["5", "neutral", null]]])
    })
  })

  describe("while roles are hidden", () => {
    beforeEach(() => controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" }))

    it("shows a shot in a neutral colour", () => {
      controller.handleUpdate({ scope: "shots", shots: [{ night: 1, target_seat: 6 }] })

      expect(cells("shots")).toEqual([["6", "neutral", null]])
    })

    it("takes no role", () => {
      controller.handleUpdate({ scope: "shots", shots: [{ night: 1, target_seat: 6 }] })
      controller.handleUpdate({ scope: "participation", seat: 6, field: "role_code", value: "mafia" })

      expect(cells("shots")).toEqual([["6", "neutral", null]])
    })

    it("takes no checks", () => {
      controller.handleUpdate({ scope: "checks", checks })

      expect([cells("don"), cells("sheriff"), block().hidden]).toEqual([[], [], true])
    })

    it("colours the shots it has once roles are shown again", () => {
      controller.handleUpdate({ scope: "shots", shots: [{ night: 1, target_seat: 6 }] })
      controller.handleUpdate({ scope: "game", field: "hide_roles", value: "0" })
      controller.handleUpdate({ scope: "participation", seat: 6, field: "role_code", value: "mafia" })

      expect(cells("shots")).toEqual([["6", "black", null]])
    })
  })
})

describe("GameOverlayController role badge colours", () => {
  let application
  let controller

  const badge = () => document.querySelector('[data-game-overlay-target="roleBadge"]')

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-game-overlay-role-badges-value='{"sheriff":"Ш","don":"Д","mafia":"М"}'>
        <div data-game-overlay-target="roleBadge" data-seat="1"></div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  })

  afterEach(() => {
    teardown(application)
  })

  it("marks the badge with its role", () => {
    controller.handleUpdate({ scope: "participation", seat: 1, field: "role_code", value: "mafia" })

    expect([badge().textContent, badge().dataset.role]).toEqual(["М", "mafia"])
  })

  it("clears the badge when the role changes to civilian", () => {
    controller.handleUpdate({ scope: "participation", seat: 1, field: "role_code", value: "sheriff" })
    controller.handleUpdate({ scope: "participation", seat: 1, field: "role_code", value: "peace" })

    expect([badge().textContent, badge().dataset.role]).toEqual(["", undefined])
  })

  it("drops the mark for a role with no badge", () => {
    controller.handleUpdate({ scope: "participation", seat: 1, field: "role_code", value: "don" })
    controller.handleUpdate({ scope: "participation", seat: 1, field: "role_code", value: null })

    expect([badge().textContent, badge().dataset.role]).toEqual(["", undefined])
  })

  it("ignores a seat with no badge on the page", () => {
    expect(() => controller.handleUpdate({ scope: "participation", seat: 9, field: "role_code", value: "peace" })).not.toThrow()
  })

  it("drops the mark when roles are hidden", () => {
    controller.handleUpdate({ scope: "participation", seat: 1, field: "role_code", value: "don" })
    controller.handleUpdate({ scope: "game", field: "hide_roles", value: "1" })

    expect(badge().dataset.role).toBeUndefined()
  })
})

describe("GameOverlayController fouls", () => {
  let application
  let controller

  const pips = (seat) => [...document.querySelectorAll(`[data-game-overlay-target="fouls"][data-seat="${seat}"] span`)].map((pip) => pip.className)

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay">
        <div class="overlay-fouls" data-game-overlay-target="fouls" data-seat="3"><span class="overlay-foul"></span></div>
        <div class="overlay-fouls" data-game-overlay-target="fouls" data-seat="4"></div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  })

  afterEach(() => {
    teardown(application)
  })

  it("draws a foul bar per foul, then a tech bar per technical foul", () => {
    controller.handleUpdate({ scope: "fouls", fouls: { 4: { fouls: 2, tech: 1 } } })

    expect(pips(4)).toEqual(["overlay-foul", "overlay-foul", "overlay-tech"])
  })

  it("draws only tech bars for a seat with technical fouls alone", () => {
    controller.handleUpdate({ scope: "fouls", fouls: { 3: { fouls: 0, tech: 2 } } })

    expect(pips(3)).toEqual(["overlay-tech", "overlay-tech"])
  })

  it("clears a seat that is no longer listed", () => {
    controller.handleUpdate({ scope: "fouls", fouls: { 4: { fouls: 1, tech: 0 } } })

    expect(pips(3)).toEqual([])
  })
})

describe("GameOverlayController info block", () => {
  let application
  let controller

  const rows = () => [...document.querySelectorAll(".overlay-info-row")].filter((row) => !row.hidden).map((row) => row.id)
  const text = (id) => document.getElementById(id).textContent
  const send = (field, value) => controller.handleUpdate({ scope: "game", field, value })

  beforeEach(async () => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-game-overlay-game-of-total-template-value="%NUMBER%/%TOTAL%">
        <div id="overlay-info">
          <div id="overlay-table-row" class="overlay-info-row"><span>Стол</span><span id="overlay-table" data-game-overlay-target="table">1</span></div>
          <div id="overlay-game-row" class="overlay-info-row"><span>Игра</span><span id="overlay-game-number" data-game-overlay-target="gameNumber" data-number="3" data-total="">3</span></div>
          <div id="overlay-tournament-row" class="overlay-info-row"><span>Турнир</span><span id="overlay-tournament" data-game-overlay-target="tournament">Кубок</span></div>
          <div id="overlay-judge-row" class="overlay-info-row" hidden><span>Судья</span><span id="overlay-judge" data-game-overlay-target="judge"></span></div>
        </div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  })

  afterEach(() => {
    teardown(application)
  })

  describe("when the judge is set", () => {
    beforeEach(() => send("judge", " Петров $& "))

    it("shows the trimmed name as is", () => {
      expect(text("overlay-judge")).toBe("Петров $&")
    })

    it("shows the judge row", () => {
      expect(rows()).toEqual(["overlay-table-row", "overlay-game-row", "overlay-tournament-row", "overlay-judge-row"])
    })
  })

  describe("when the table number changes", () => {
    beforeEach(() => send("table_number", "2"))

    it("shows the new number", () => {
      expect(text("overlay-table")).toBe("2")
    })

    it("keeps the table row", () => {
      expect(rows()).toEqual(["overlay-table-row", "overlay-game-row", "overlay-tournament-row"])
    })
  })

  describe("when the table number is cleared", () => {
    beforeEach(() => send("table_number", "  "))

    it("empties the value", () => {
      expect(text("overlay-table")).toBe("")
    })

    it("leaves the table row out", () => {
      expect(rows()).toEqual(["overlay-game-row", "overlay-tournament-row"])
    })
  })

  describe("when the judge is cleared after being set", () => {
    beforeEach(() => {
      send("judge", "Петров")
      send("judge", null)
    })

    it("leaves the judge row out", () => {
      expect([text("overlay-judge"), rows()]).toEqual(["", ["overlay-table-row", "overlay-game-row", "overlay-tournament-row"]])
    })
  })

  describe("when the competition changes", () => {
    beforeEach(() => send("competition", " Кубок Зимы $& "))

    it("shows the trimmed name as is", () => {
      expect(text("overlay-tournament")).toBe("Кубок Зимы $&")
    })

    it("keeps the tournament row", () => {
      expect(rows()).toEqual(["overlay-table-row", "overlay-game-row", "overlay-tournament-row"])
    })
  })

  describe("when the total is set", () => {
    beforeEach(() => send("games_total", " 8 "))

    it("shows the game out of the total", () => {
      expect(text("overlay-game-number")).toBe("3/8")
    })

    it("keeps the game number after it changes", () => {
      send("game_number", "4")

      expect(text("overlay-game-number")).toBe("4/8")
    })

    it("shows the number alone once the total is cleared", () => {
      send("games_total", null)

      expect(text("overlay-game-number")).toBe("3")
    })
  })

  describe("when the game and table info are hidden", () => {
    beforeEach(() => {
      send("hide_game_info", "1")
      send("hide_table_info", "1")
    })

    it("marks the canvas so the stylesheet leaves out both rows", () => {
      expect([...document.getElementById("game-overlay").classList]).toEqual(["overlay-canvas--hide-game-info", "overlay-canvas--hide-table-info"])
    })
  })

  describe("when another game field changes", () => {
    beforeEach(() => send("name", "Финал"))

    it("leaves the info block untouched", () => {
      expect([text("overlay-table"), text("overlay-game-number"), text("overlay-tournament"), text("overlay-judge"), rows()])
        .toEqual(["1", "3", "Кубок", "", ["overlay-table-row", "overlay-game-row", "overlay-tournament-row"]])
    })
  })
})

describe("GameOverlayController OBS scenes", () => {
  let application
  let controller

  const mount = async (search, phase = "day") => {
    window.history.replaceState({}, "", `/games/g/overlay${search}`)
    document.body.innerHTML = `
      <div id="game-overlay"
           data-controller="game-overlay"
           data-game-overlay-game-id-value="7"
           data-game-overlay-phase-value="${phase}"></div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  }

  beforeEach(() => {
    window.obsstudio = {
      getControlLevel: vi.fn((callback) => callback(4)),
      getScenes: vi.fn((callback) => callback(["День", "Голосование", "Ночь"])),
      setCurrentScene: vi.fn()
    }
  })

  afterEach(() => {
    teardown(application)
    delete window.obsstudio
    window.localStorage.clear()
    window.history.replaceState({}, "", "/")
  })

  describe("when the URL names the scenes", () => {
    beforeEach(() => mount("?scene_day=День&scene_voting=Голосование"))

    it("switches to the scene of the phase on load", () => {
      expect(window.obsstudio.setCurrentScene.mock.calls).toEqual([["День"]])
    })

    it("remembers the phase under this game", () => {
      expect(window.localStorage.getItem("obs-scene-phase:7")).toBe("day")
    })

    it("switches on a phase broadcast", () => {
      controller.handleUpdate({ scope: "phase", phase: "voting" })

      expect(window.obsstudio.setCurrentScene.mock.calls.at(-1)).toEqual(["Голосование"])
    })
  })

  describe("when the URL names a scene of another phase only", () => {
    beforeEach(() => mount("?scene_night=Ночь"))

    it("leaves the scene alone in the unnamed phase", () => {
      expect(window.obsstudio.getControlLevel).not.toHaveBeenCalled()
    })

    it("switches once the named phase comes", () => {
      controller.handleUpdate({ scope: "phase", phase: "night" })

      expect(window.obsstudio.setCurrentScene.mock.calls).toEqual([["Ночь"]])
    })
  })

  describe("when the URL only asks for switching without naming scenes", () => {
    beforeEach(() => mount("?obs_scenes=1"))

    it("does not switch on load", () => {
      expect(window.obsstudio.getControlLevel).not.toHaveBeenCalled()
    })
  })

  describe("when the URL gives a scene name of its own", () => {
    beforeEach(() => mount("?scene_day=Голосование"))

    it("uses the name from the URL", () => {
      expect(window.obsstudio.setCurrentScene.mock.calls).toEqual([["Голосование"]])
    })
  })

  describe("when the phase was already shown before a reload", () => {
    beforeEach(() => {
      window.localStorage.setItem("obs-scene-phase:7", "day")
      return mount("?scene_day=День")
    })

    it("leaves the operator's scene alone", () => {
      expect(window.obsstudio.setCurrentScene).not.toHaveBeenCalled()
    })
  })

  describe("when the URL does not opt in", () => {
    beforeEach(() => mount(""))

    it("does not switch on load", () => {
      expect(window.obsstudio.getControlLevel).not.toHaveBeenCalled()
    })

    it("ignores phase broadcasts", () => {
      controller.handleUpdate({ scope: "phase", phase: "night" })

      expect(window.obsstudio.getControlLevel).not.toHaveBeenCalled()
    })
  })
})

describe("GameOverlayController OBS scene of the technical pause", () => {
  let application
  let controller

  const labels = { phases: { day: "День", pause: "Техническая пауза" }, modes: {} }
  const pause = { phase: "pause", timer: null, speaker_seat: null }
  const day = { phase: "day", timer: null, speaker_seat: null }
  const scenes = () => window.obsstudio.setCurrentScene.mock.calls.flat()
  const receive = (data) => controller.handleUpdate(data)

  const mount = async ({ search = "?scene_day=День&scene_voting=Голосование&scene_finished=Итоги&scene_pause=Пауза", phase = "day", hostState = {} } = {}) => {
    window.history.replaceState({}, "", `/games/g/overlay${search}`)
    document.body.innerHTML = `
      <div id="game-overlay"
           data-controller="game-overlay"
           data-game-overlay-game-id-value="7"
           data-game-overlay-version-value="v1"
           data-game-overlay-phase-value="${phase}"
           data-game-overlay-host-state-value='${JSON.stringify(hostState)}'
           data-game-overlay-host-state-labels-value='${JSON.stringify(labels)}'></div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  }

  beforeEach(() => {
    vi.useFakeTimers()
    let program = "Камера"
    window.obsstudio = {
      getControlLevel: vi.fn((callback) => callback(4)),
      getScenes: vi.fn((callback) => callback(["День", "Голосование", "Итоги", "Пауза", "Камера"])),
      getCurrentScene: vi.fn((callback) => callback({ name: program })),
      setCurrentScene: vi.fn((name) => { program = name })
    }
  })

  afterEach(() => {
    teardown(application)
    vi.useRealTimers()
    delete window.obsstudio
    window.localStorage.clear()
    window.history.replaceState({}, "", "/")
  })

  describe("when the host announces a pause", () => {
    beforeEach(async () => {
      await mount()
      receive({ scope: "host_state", ...pause })
    })

    it("switches to the pause scene", () => {
      expect(scenes()).toEqual(["День", "Пауза"])
    })

    it("does not switch again on the heartbeat", () => {
      vi.advanceTimersByTime(30000)
      receive({ scope: "host_state", ...pause })

      expect(scenes()).toEqual(["День", "Пауза"])
    })

    it("keeps the pause scene through a journal phase", () => {
      receive({ scope: "phase", phase: "voting" })

      expect(scenes()).toEqual(["День", "Пауза"])
    })

    it("switches back to the scene of the journal phase when the pause ends", () => {
      receive({ scope: "phase", phase: "voting" })
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["День", "Пауза", "Голосование"])
    })

    it("switches back once the pause is older than ninety seconds", () => {
      vi.advanceTimersByTime(90250)

      expect(scenes()).toEqual(["День", "Пауза", "День"])
    })

    it("stays on the pause scene up to ninety seconds", () => {
      vi.advanceTimersByTime(89750)

      expect(scenes()).toEqual(["День", "Пауза"])
    })

    it("switches to the finished scene when the game finishes", () => {
      receive({ scope: "phase", phase: "finished" })

      expect(scenes()).toEqual(["День", "Пауза", "Итоги"])
    })

    it("keeps the pause scene when the judge hides the phase and the timer", () => {
      receive({ scope: "game", field: "hide_host_state", value: "1" })
      vi.advanceTimersByTime(1000)

      expect(scenes()).toEqual(["День", "Пауза"])
    })
  })

  describe("when the page loads during a pause", () => {
    beforeEach(() => mount({ hostState: { ...pause, age_ms: 1000 } }))

    it("switches to the pause scene", () => {
      expect(scenes()).toEqual(["Пауза"])
    })
  })

  describe("when the page loads after the pause went stale", () => {
    beforeEach(() => mount({ hostState: { ...pause, age_ms: 95000 } }))

    it("switches to the scene of the journal phase", () => {
      expect(scenes()).toEqual(["День"])
    })
  })

  describe("when the URL names no pause scene", () => {
    beforeEach(async () => {
      await mount({ search: "?scene_day=День&scene_voting=Голосование" })
      receive({ scope: "host_state", ...pause })
    })

    it("leaves the scene alone during the pause", () => {
      expect(scenes()).toEqual(["День"])
    })

    it("does not switch when the pause ends", () => {
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["День"])
    })

    it("still follows the journal during the pause", () => {
      receive({ scope: "phase", phase: "voting" })

      expect(scenes()).toEqual(["День", "Голосование"])
    })
  })

  describe("when the URL names only the pause scene", () => {
    beforeEach(async () => {
      await mount({ search: "?scene_pause=Пауза" })
      receive({ scope: "host_state", ...pause })
    })

    it("switches to it during the pause", () => {
      expect(scenes()).toEqual(["Пауза"])
    })

    it("switches back to the scene from before the pause when the pause ends", () => {
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["Пауза", "Камера"])
    })

    it("switches back to the scene from before the pause once the pause is older than ninety seconds", () => {
      vi.advanceTimersByTime(90250)

      expect(scenes()).toEqual(["Пауза", "Камера"])
    })

    it("does not switch again on later host states and journal phases", () => {
      receive({ scope: "host_state", ...day })
      vi.advanceTimersByTime(90250)
      receive({ scope: "phase", phase: "voting" })
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["Пауза", "Камера"])
    })

    it("switches back to the scene from before the pause after a reload during it", async () => {
      teardown(application)
      await mount({ search: "?scene_pause=Пауза", hostState: { ...pause, age_ms: 1000 } })
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["Пауза", "Камера"])
    })

    it("keeps the scene from before the pause under this game", () => {
      expect(window.localStorage.getItem("obs-scene-before-pause:7")).toBe("Камера")
    })
  })

  describe("when the URL names the pause scene and a scene of another phase", () => {
    beforeEach(async () => {
      await mount({ search: "?scene_voting=Голосование&scene_pause=Пауза" })
      receive({ scope: "host_state", ...pause })
    })

    it("switches to the scene of the journal phase reached during the pause", () => {
      receive({ scope: "phase", phase: "voting" })
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["Пауза", "Голосование"])
    })

    it("switches back to the scene from before the pause in a phase without a scene", () => {
      receive({ scope: "host_state", ...day })

      expect(scenes()).toEqual(["Пауза", "Камера"])
    })
  })

  describe("on a finished game", () => {
    beforeEach(() => mount({ phase: "finished", hostState: { ...pause, age_ms: 0 } }))

    it("keeps the finished scene", () => {
      expect(scenes()).toEqual(["Итоги"])
    })
  })
})

describe("GameOverlayController reconnection", () => {
  let application
  let controller

  beforeEach(async () => {
    document.body.innerHTML = `<div id="game-overlay" data-controller="game-overlay" data-game-overlay-game-id-value="7"></div>`
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
    controller.reload = vi.fn()
  })

  afterEach(() => {
    teardown(application)
  })

  it("does not reload on the first connection", () => {
    cable.callbacks.connected()

    expect(controller.reload).not.toHaveBeenCalled()
  })

  it("reloads after a lost connection, since an update may have been missed", () => {
    cable.callbacks.connected()
    cable.callbacks.connected()

    expect(controller.reload).toHaveBeenCalledTimes(1)
  })

  it("subscribes to the protocol of its game", () => {
    expect(cable.params).toEqual({ channel: "GameProtocolChannel", game_id: 7 })
  })

  it("passes the updates on without reloading", () => {
    controller.handleUpdate = vi.fn()
    cable.callbacks.received({ scope: "fouls", fouls: {} })

    expect([controller.handleUpdate.mock.calls, controller.reload.mock.calls.length]).toEqual([[[{ scope: "fouls", fouls: {} }]], 0])
  })
})

describe("GameOverlayController change before the first subscription", () => {
  let application
  let controller

  const draw = async ({ gameId = 7, version = "v1", phase = "day" } = {}) => {
    teardown(application)
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay" data-game-overlay-game-id-value="${gameId}"
           data-game-overlay-version-value="${version}" data-game-overlay-phase-value="${phase}"></div>`
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
    controller.reload = vi.fn()
  }

  const answer = (version) => cable.callbacks.received({ scope: "version", version, host_state: {} })

  beforeEach(async () => {
    window.sessionStorage.clear()
    cable.perform.mockClear()
    await draw()
  })

  afterEach(() => {
    teardown(application)
  })

  it("asks for the current version only once it is subscribed", () => {
    const askedBefore = cable.perform.mock.calls.length
    cable.callbacks.connected()

    expect([askedBefore, cable.perform.mock.calls]).toEqual([0, [["report_version"]]])
  })

  it("does not ask on a reconnect, which reloads anyway", () => {
    cable.callbacks.connected()
    cable.callbacks.connected()

    expect(cable.perform).toHaveBeenCalledOnce()
  })

  it("stays when the version is the one it was drawn with", () => {
    answer("v1")

    expect(controller.reload).not.toHaveBeenCalled()
  })

  it("reloads when the version is another one", () => {
    answer("v2")

    expect(controller.reload).toHaveBeenCalledOnce()
  })

  it("does not reload again when the reload drew the same version", async () => {
    answer("v2")
    await draw()
    answer("v2")

    expect(controller.reload).not.toHaveBeenCalled()
  })

  it("still reloads the overlay of another game", async () => {
    answer("v2")
    await draw({ gameId: 8 })
    answer("v2")

    expect(controller.reload).toHaveBeenCalledOnce()
  })

  it("ignores a message it does not know", () => {
    cable.callbacks.received({ scope: "unknown" })

    expect(controller.reload).not.toHaveBeenCalled()
  })

  it("reloads when its subscription is refused because the game has finished", () => {
    cable.callbacks.received({ scope: "finished" })

    expect(controller.reload).toHaveBeenCalledOnce()
  })

  it("does not reload again when the next subscription is refused too", async () => {
    cable.callbacks.received({ scope: "finished" })
    await draw()
    cable.callbacks.received({ scope: "finished" })

    expect(controller.reload).not.toHaveBeenCalled()
  })

  it("stays when it already shows the game finished", async () => {
    await draw({ phase: "finished" })
    cable.callbacks.received({ scope: "finished" })

    expect(controller.reload).not.toHaveBeenCalled()
  })
})

describe("GameOverlayController host state", () => {
  let application
  let controller

  const labels = {
    phases: { deal: "Раздача", day: "День", night: "Ночь", pause: "Техническая пауза" },
    modes: { speech: "Речь", defence: "Оправдание", leaving: "Прощальная речь", deal: "Договорка" }
  }
  const speech = { phase: "day", timer: { mode: "speech", remaining_ms: 42000, total_ms: 60000, running: true }, speaker_seat: 7 }
  const plate = () => document.getElementById("plate")
  const shown = () => !plate().hidden
  const label = () => document.getElementById("plate-label").textContent
  const clock = () => document.getElementById("plate-clock").textContent
  const progress = () => document.getElementById("plate-progress").style.width
  const speakers = () => [...document.querySelectorAll(".overlay-tile--speaker")].map((tile) => tile.dataset.seat)
  const receive = (data) => controller.handleUpdate(data)

  const mount = async ({ phase = "day", hostState = {} } = {}) => {
    document.body.innerHTML = `
      <div id="game-overlay" data-controller="game-overlay"
           data-game-overlay-version-value="v1"
           data-game-overlay-phase-value="${phase}"
           data-game-overlay-host-state-value='${JSON.stringify(hostState)}'
           data-game-overlay-host-state-labels-value='${JSON.stringify(labels)}'>
        <div id="plate" data-game-overlay-target="hostState" hidden>
          <span id="plate-label" data-game-overlay-target="hostStateLabel"></span>
          <span id="plate-clock" data-game-overlay-target="hostStateClock"></span>
          <span id="plate-bar" data-game-overlay-target="hostStateBar"><span id="plate-progress" data-game-overlay-target="hostStateProgress"></span></span>
        </div>
        <div data-game-overlay-target="tile" data-seat="6"></div>
        <div data-game-overlay-target="tile" data-seat="7"></div>
      </div>
    `
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
    controller = application.getControllerForElementAndIdentifier(document.getElementById("game-overlay"), "game-overlay")
  }

  beforeEach(() => {
    vi.useFakeTimers()
  })

  afterEach(() => {
    teardown(application)
    vi.useRealTimers()
  })

  describe("without a host state", () => {
    beforeEach(() => mount())

    it("keeps the plate hidden", () => {
      expect([shown(), speakers()]).toEqual([false, []])
    })

    it("runs no timer", () => {
      expect(vi.getTimerCount()).toBe(0)
    })
  })

  describe("with the stored state on page load", () => {
    beforeEach(() => mount({ hostState: { ...speech, age_ms: 2500 } }))

    it("shows the phase, the mode and the time left after the state's age", () => {
      expect([shown(), label(), clock()]).toEqual([true, "День · Речь", "0:40"])
    })

    it("fills the bar with the share of time left", () => {
      expect(parseFloat(progress())).toBeCloseTo((39500 / 60000) * 100, 3)
    })

    it("highlights the speaker's tile", () => {
      expect(speakers()).toEqual(["7"])
    })

    it("ticks down on its own clock", () => {
      vi.advanceTimersByTime(1000)

      expect(clock()).toBe("0:39")
    })

    it("turns low at ten seconds left", () => {
      vi.advanceTimersByTime(29500)

      expect([clock(), plate().classList.contains("overlay-host-state--low")]).toEqual(["0:10", true])
    })

    it("is not low before that", () => {
      vi.advanceTimersByTime(29000)

      expect(plate().classList.contains("overlay-host-state--low")).toBe(false)
    })

    it("hides once the state is older than ninety seconds", () => {
      vi.advanceTimersByTime(87750)

      expect([shown(), speakers(), vi.getTimerCount()]).toEqual([false, [], 0])
    })

    it("stays shown up to ninety seconds", () => {
      vi.advanceTimersByTime(87400)

      expect(shown()).toBe(true)
    })

    it("shows again when a fresh state comes after going stale", () => {
      vi.advanceTimersByTime(100000)
      receive({ scope: "host_state", ...speech, speaker_seat: 6 })

      expect([shown(), clock(), speakers()]).toEqual([true, "0:42", ["6"]])
    })

    it("stops ticking when the overlay goes away", () => {
      teardown(application)
      application = null

      expect(vi.getTimerCount()).toBe(0)
    })
  })

  describe("with a broadcast", () => {
    beforeEach(async () => {
      await mount()
      vi.advanceTimersByTime(5000)
      receive({ scope: "host_state", ...speech })
    })

    it("starts counting from its arrival", () => {
      expect([shown(), clock()]).toEqual([true, "0:42"])
    })

    it("restarts the count with each state", () => {
      vi.advanceTimersByTime(3000)
      receive({ scope: "host_state", ...speech, timer: { ...speech.timer, remaining_ms: 30000 } })

      expect(clock()).toBe("0:30")
    })

    it("counts from when the server received the state when the message says how long ago", () => {
      receive({ scope: "host_state", ...speech, age_ms: 2500 })

      expect(clock()).toBe("0:40")
    })

    it("keeps one ticker for many states", () => {
      receive({ scope: "host_state", ...speech })

      expect(vi.getTimerCount()).toBe(1)
    })

    it("moves the highlight with the speaker", () => {
      receive({ scope: "host_state", ...speech, speaker_seat: 6 })

      expect(speakers()).toEqual(["6"])
    })

    it("hides when the game finishes", () => {
      receive({ scope: "phase", phase: "finished" })

      expect([shown(), speakers(), vi.getTimerCount()]).toEqual([false, [], 0])
    })

    it("keeps showing on another journal phase", () => {
      receive({ scope: "phase", phase: "voting" })

      expect(shown()).toBe(true)
    })

    it("keeps the state through an update it does not know", () => {
      receive({ scope: "unknown" })

      expect([shown(), clock()]).toEqual([true, "0:42"])
    })
  })

  describe("with the answer to the page's question after the first subscription", () => {
    const night = { phase: "night", timer: null, speaker_seat: null }
    const answer = (hostState, version = "v1") => receive({ scope: "version", version, host_state: hostState })

    beforeEach(async () => {
      window.sessionStorage.clear()
      await mount({ hostState: { ...night, age_ms: 0 } })
      controller.reload = vi.fn()
    })

    it("shows the state missed before the subscription, by its age, without reloading", () => {
      answer({ ...speech, age_ms: 2500 })

      expect([label(), clock(), controller.reload.mock.calls.length]).toEqual(["День · Речь", "0:40", 0])
    })

    it("hides the plate when there is no state any more", () => {
      answer({})

      expect(shown()).toBe(false)
    })

    it("keeps a state heard live, which the answer may be older than", () => {
      receive({ scope: "host_state", ...speech })
      answer({ ...night, age_ms: 10 })

      expect(label()).toBe("День · Речь")
    })

    it("leaves the state to the reload when the page is behind, since hiding the plate may be what it missed", () => {
      answer({ ...speech, age_ms: 0 }, "v2")

      expect([label(), controller.reload.mock.calls.length]).toEqual(["Ночь", 1])
    })

    it("keeps the state when the version comes alone", () => {
      receive({ scope: "version", version: "v1" })

      expect(label()).toBe("Ночь")
    })
  })

  describe("with a stopped timer", () => {
    beforeEach(() => mount({ hostState: { phase: "pause", timer: { mode: "pause", remaining_ms: 90000, total_ms: 90000, running: false }, speaker_seat: null, age_ms: 0 } }))

    it("dims the digits and names the pause alone", () => {
      expect([label(), clock(), plate().classList.contains("overlay-host-state--paused")]).toEqual(["Техническая пауза", "1:30", true])
    })

    it("does not tick", () => {
      vi.advanceTimersByTime(5000)

      expect(clock()).toBe("1:30")
    })

    it("still goes stale", () => {
      vi.advanceTimersByTime(90250)

      expect(shown()).toBe(false)
    })
  })

  describe("with a running timer", () => {
    beforeEach(() => mount({ hostState: { ...speech, age_ms: 0 } }))

    it("does not dim the digits", () => {
      expect(plate().classList.contains("overlay-host-state--paused")).toBe(false)
    })
  })

  describe("without a timer", () => {
    beforeEach(async () => {
      await mount({ hostState: { ...speech, age_ms: 0 } })
      receive({ scope: "host_state", phase: "night", timer: null, speaker_seat: null })
    })

    it("shows the phase alone, without the clock and the bar", () => {
      expect([shown(), label(), document.getElementById("plate-clock").hidden, document.getElementById("plate-bar").hidden])
        .toEqual([true, "Ночь", true, true])
    })

    it("clears the clock and the bar it hides", () => {
      expect([clock(), progress()]).toEqual(["", "0%"])
    })

    it("marks the plate as phase only", () => {
      expect(plate().classList.contains("overlay-host-state--phase-only")).toBe(true)
    })

    it("highlights no tile at night", () => {
      expect(speakers()).toEqual([])
    })

    it("brings the clock and the bar back with the next timer", () => {
      receive({ scope: "host_state", ...speech })

      expect([document.getElementById("plate-clock").hidden, document.getElementById("plate-bar").hidden, plate().classList.contains("overlay-host-state--phase-only")])
        .toEqual([false, false, false])
    })
  })

  describe("with the display setting", () => {
    const canvas = () => document.getElementById("game-overlay")

    beforeEach(() => mount({ hostState: { ...speech, age_ms: 0 } }))

    it("marks the canvas when the judge hides the phase and the timer", () => {
      receive({ scope: "game", field: "hide_host_state", value: "1" })

      expect(canvas().classList.contains("overlay-canvas--hide-host-state")).toBe(true)
    })

    it("unmarks it when the judge shows them again", () => {
      canvas().classList.add("overlay-canvas--hide-host-state")
      receive({ scope: "game", field: "hide_host_state", value: "0" })

      expect(canvas().classList.contains("overlay-canvas--hide-host-state")).toBe(false)
    })
  })

  describe("on a finished game", () => {
    beforeEach(() => mount({ phase: "finished", hostState: { ...speech, age_ms: 0 } }))

    it("keeps the plate hidden", () => {
      expect([shown(), speakers()]).toEqual([false, []])
    })
  })
})

describe("GameOverlayController connection mark", () => {
  let application

  const canvas = () => document.getElementById("game-overlay")

  beforeEach(async () => {
    document.body.innerHTML = '<div id="game-overlay" data-controller="game-overlay"></div>'
    application = Application.start()
    application.register("game-overlay", GameOverlayController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  it("marks the canvas as connected", () => {
    expect(canvas().dataset.gameOverlayConnected).toBe("true")
  })

  it("clears the mark on disconnect", () => {
    stopApplication(application)

    expect(canvas().dataset.gameOverlayConnected).toBeUndefined()
  })
})
