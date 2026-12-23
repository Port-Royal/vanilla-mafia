import { Application } from "@hotwired/stimulus"
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { stopApplication, teardown } from "../support/stimulus.js"
import PlayerSelectController from "../../../app/javascript/controllers/player_select_controller.js"

describe("PlayerSelectController", () => {
  let application
  let scrollIntoView

  const html = `
    <template id="player-options">
      <button type="button" class="w-full" data-player-select-target="option" data-player-name="Anna"
              data-action="mouseenter->player-select#hover">Anna</button>
      <button type="button" class="w-full" data-player-select-target="option" data-player-name="Boris"
              data-action="mouseenter->player-select#hover">Boris</button>
      <button type="button" class="w-full" data-player-select-target="option" data-player-name="Vera"
              data-action="mouseenter->player-select#hover">Vera</button>
    </template>
    <div data-controller="player-select">
      <input data-player-select-target="search"
             data-action="focus->player-select#open input->player-select#filter keydown->player-select#onKeydown">
      <div data-player-select-target="menu" class="hidden"></div>
    </div>
  `

  const search = () => document.querySelector("input")
  const options = () => Array.from(document.querySelectorAll("[data-player-select-target='menu'] button"))
  const washed = () => options().filter((option) => option.classList.contains("bg-gold-wash")).map((option) => option.textContent)
  const visible = () => options().filter((option) => !option.classList.contains("hidden")).map((option) => option.textContent)
  const type = async (value) => {
    search().value = value
    search().dispatchEvent(new Event("input", { bubbles: true }))
    await Promise.resolve()
  }
  const press = async (key) => {
    search().dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true }))
    await Promise.resolve()
  }

  beforeEach(async () => {
    scrollIntoView = vi.fn()
    Element.prototype.scrollIntoView = scrollIntoView
    document.body.innerHTML = html
    application = Application.start()
    application.register("player-select", PlayerSelectController)
    await Promise.resolve()
  })

  afterEach(() => {
    teardown(application)
  })

  describe("when the arrow key opens the menu", () => {
    beforeEach(async () => press("ArrowDown"))

    it("washes the first option gold", () => {
      expect(washed()).toEqual(["Anna"])
    })

    it("scrolls the washed option into view", () => {
      expect(scrollIntoView).toHaveBeenCalledWith({ block: "nearest" })
    })
  })

  describe("when the arrow key moves on", () => {
    beforeEach(async () => {
      await press("ArrowDown")
      await press("ArrowDown")
    })

    it("moves the wash to the next option", () => {
      expect(washed()).toEqual(["Boris"])
    })
  })

  describe("when the mouse hovers an option", () => {
    beforeEach(async () => {
      await press("ArrowDown")
      options()[1].dispatchEvent(new MouseEvent("mouseenter"))
      await Promise.resolve()
    })

    it("moves the wash to the hovered option", () => {
      expect(washed()).toEqual(["Boris"])
    })
  })

  describe("when the query changes", () => {
    beforeEach(async () => {
      await press("ArrowDown")
      await type("")
    })

    it("clears the wash", () => {
      expect(washed()).toEqual([])
    })
  })

  describe("when the arrow key follows a query change", () => {
    beforeEach(async () => {
      await press("ArrowDown")
      await type("")
      await press("ArrowDown")
    })

    it("starts the wash from the first option again", () => {
      expect(washed()).toEqual(["Anna"])
    })
  })

  describe("when the query is typed in another case with spaces", () => {
    beforeEach(async () => {
      await press("ArrowDown")
      await type("  ANN ")
    })

    it("shows only the matching option", () => {
      expect(visible()).toEqual(["Anna"])
    })
  })

  // Tab moves on to the next seat; the menu must not keep focus or swallow the key.
  describe("when Tab is pressed on a washed option", () => {
    let event
    let changes

    beforeEach(async () => {
      changes = vi.fn()
      search().addEventListener("change", changes)
      await press("ArrowDown")
      event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true })
      search().dispatchEvent(event)
      await Promise.resolve()
    })

    it("takes the washed player", () => {
      expect(search().value).toEqual("Anna")
    })

    it("tells the form the seat changed", () => {
      expect(changes).toHaveBeenCalledTimes(1)
    })

    it("closes the menu", () => {
      expect(options()).toEqual([])
    })

    it("leaves the key to move focus", () => {
      expect(event.defaultPrevented).toBe(false)
    })
  })

  // A typed prefix saved as it is would create a player named "Bo"; Tab takes the player it can only mean.
  describe("when Tab is pressed with the menu open and nothing washed", () => {
    let changes

    const tabAfterTyping = async (value) => {
      search().dispatchEvent(new Event("focus"))
      await type(value)
      await press("Tab")
    }

    beforeEach(() => {
      changes = vi.fn()
      search().addEventListener("change", changes)
    })

    describe("and the typed text matches one player", () => {
      beforeEach(async () => tabAfterTyping("Bo"))

      it("takes that player", () => {
        expect(search().value).toEqual("Boris")
      })

      it("tells the form the seat changed", () => {
        expect(changes).toHaveBeenCalledTimes(1)
      })

      // The options are buttons: left in the menu, they would take the focus Tab moves on.
      it("closes the menu at once", () => {
        expect([options(), document.querySelector("[data-player-select-target='menu']").classList.contains("hidden")]).toEqual([[], true])
      })
    })

    describe("and the typed text matches several players", () => {
      beforeEach(async () => tabAfterTyping("a"))

      it("keeps the typed text", () => {
        expect([search().value, changes.mock.calls.length]).toEqual(["a", 0])
      })

      it("closes the menu at once", () => {
        expect(options()).toEqual([])
      })
    })

    describe("and the typed text is a whole name in another case", () => {
      beforeEach(async () => {
        const template = document.getElementById("player-options")
        template.innerHTML += `<button type="button" data-player-select-target="option" data-player-name="Annabel">Annabel</button>`
        await tabAfterTyping(" anna ")
      })

      it("takes the player of that name, though another name starts with it", () => {
        expect(search().value).toEqual("Anna")
      })
    })

    describe("and the typed text matches no player", () => {
      beforeEach(async () => tabAfterTyping("Zed"))

      it("keeps the typed text for a new player", () => {
        expect([search().value, changes.mock.calls.length]).toEqual(["Zed", 0])
      })
    })

    describe("and the field is empty with one player left", () => {
      beforeEach(async () => {
        const template = document.getElementById("player-options")
        template.content.querySelectorAll("[data-player-name='Anna'], [data-player-name='Vera']").forEach((option) => option.remove())
        await tabAfterTyping("")
      })

      it("leaves the seat empty", () => {
        expect([search().value, changes.mock.calls.length]).toEqual(["", 0])
      })
    })

    describe("and the field already holds the player's name", () => {
      beforeEach(async () => tabAfterTyping("Boris"))

      it("sends no change", () => {
        expect([search().value, changes.mock.calls.length]).toEqual(["Boris", 0])
      })
    })
  })

  describe("when Tab is pressed with the menu closed", () => {
    let changes

    beforeEach(() => {
      changes = vi.fn()
      search().addEventListener("change", changes)
    })

    describe("and the field is empty", () => {
      beforeEach(async () => press("Tab"))

      it("changes nothing", () => {
        expect([search().value, changes.mock.calls.length]).toEqual(["", 0])
      })
    })

    // Escape closes the menu, and typing on does not open it again.
    describe("and the typed text matches one player", () => {
      beforeEach(async () => {
        await press("ArrowDown")
        await press("Escape")
        await type("ver")
        await press("Tab")
      })

      it("takes that player", () => {
        expect([search().value, changes.mock.calls.length]).toEqual(["Vera", 1])
      })

      it("leaves the menu closed", () => {
        expect(options()).toEqual([])
      })
    })
  })

  describe("when Escape is pressed with the menu open", () => {
    beforeEach(async () => {
      await press("ArrowDown")
      await press("Escape")
    })

    it("closes the menu", () => {
      expect(options()).toEqual([])
    })
  })

  describe("when connected", () => {
    const element = () => document.querySelector("[data-controller='player-select']")

    it("marks its element as connected", () => {
      expect(element().dataset.playerSelectConnected).toBe("true")
    })

    it("clears the mark on disconnect", () => {
      stopApplication(application)

      expect(element().dataset.playerSelectConnected).toBeUndefined()
    })
  })
})
