import { describe, expect, it } from "vitest"
import {
  claimNeeded, clock, discardDialog, droppedActions, isMine, leads, readOnlyFor, writerHtml, writerId, writerName
} from "../../../app/javascript/live_protocol/writer.js"

function memoryStorage(initial = {}) {
  const data = { ...initial }
  return { getItem: (key) => data[key] ?? null, setItem: (key, value) => { data[key] = value }, data }
}

const texts = {
  read_only_api: "API %{device} (%{user}) с %{time}",
  read_only_web: "WEB %{user} с %{time}",
  read_only_hint: "только просмотр",
  take_over: "Забрать игру",
  take_back: "Забрать игру обратно",
  confirm_title: "Забрать игру?",
  taking_over: "Забираю игру…",
  take_over_offline: "нет связи <offline>",
  take_over_finished: "игра завершена",
  take_over_failed: "сервер не дал",
  take_over_unread: "протокол не загрузился",
  confirm_text: "%{writer} перестанет записывать",
  cancel: "Отмена",
  name_api: "MafHost «%{device}»",
  name_web: "%{user}",
  lost: "Игру забрал %{writer} в %{time}",
  dropped_one: "%{count} действие",
  dropped_few: "%{count} действия",
  dropped_many: "%{count} действий",
  dropped_other: "%{count} действия?",
  here: { lost: "Изменён в другой вкладке", moved: "Перешла <в другую>", take_back: "Продолжить", confirm_title: "Продолжить здесь?", confirm_text: "В одной вкладке", take_over: "Продолжить запись" }
}
const mafhost = { kind: "api_token", device: "Pixel <8>", user: "Mr. Wolf", claimed_at: "2026-12-02T15:00:00.000Z" }
const browser = { kind: "web", user: "Анна", claimed_at: "2026-12-02T14:58:00.000Z", web_id: "w1", user_id: 3 }
const self = { webId: "w1", userId: 3 }
const options = { hour12: false, locale: "ru", timeZone: "Europe/Moscow" }

describe("writerId", () => {
  it("draws an id once per game and keeps it", () => {
    const storage = memoryStorage()
    const first = writerId(storage, 7, () => "new-id")

    expect([first, writerId(storage, 7, () => "other"), storage.data.live_protocol_writer_7]).toEqual(["new-id", "new-id", "new-id"])
  })

  it("keeps one id per game", () => {
    const storage = memoryStorage({ live_protocol_writer_7: "seven" })

    expect(writerId(storage, 8, () => "eight")).toBe("eight")
  })

  it("still gives an id when the storage is blocked", () => {
    const blocked = { getItem: () => { throw new Error("blocked") }, setItem: () => { throw new Error("blocked") } }

    expect(writerId(blocked, 7, () => "page-id")).toBe("page-id")
  })

  it("draws a random UUID by default", () => {
    expect(writerId(memoryStorage(), 7)).toMatch(/^[0-9a-f-]{36}$/)
  })
})

describe("who leads", () => {
  it("leads while not released", () => {
    expect([leads(browser), leads({ ...browser, released_at: "2026-12-02T15:00:00.000Z" }), leads(null)]).toEqual([true, false, false])
  })

  it("knows itself by its web id and its user", () => {
    expect([
      isMine(browser, self),
      isMine(browser, { ...self, webId: "w2" }),
      isMine(browser, { ...self, userId: 4 }),
      isMine({ ...mafhost, web_id: "w1", user_id: 3 }, self),
      isMine(null, self)
    ]).toEqual([true, false, false, false, false])
  })

  it("is read-only only while another writer leads", () => {
    expect([readOnlyFor(mafhost, self), readOnlyFor(browser, self), readOnlyFor({ ...mafhost, released_at: "x" }, self), readOnlyFor(null, self)])
      .toEqual([true, false, false, false])
  })

  it("is read-only while another user leads from this browser", () => {
    expect(readOnlyFor(browser, { ...self, userId: 4 })).toBe(true)
  })

  it("claims first only a free game another writer led last", () => {
    expect([
      claimNeeded({ ...mafhost, released_at: "x" }, self),
      claimNeeded({ ...browser, released_at: "x" }, self),
      claimNeeded({ ...browser, released_at: "x" }, { ...self, userId: 4 }),
      claimNeeded(mafhost, self),
      claimNeeded(null, self)
    ]).toEqual([true, false, true, false, false])
  })
})

describe("droppedActions", () => {
  it("counts the judge actions still in the queue", () => {
    const items = [
      { type: "claim" },
      { type: "post", events: [{ client_id: "c1", action_id: "a1" }, { client_id: "c2", action_id: "a1" }] },
      { type: "post", events: [{ client_id: "c3", action_id: "a2" }] },
      { type: "delete", actionId: "a0" },
      { type: "delete", actionId: "a2" },
      { type: "delete", actionId: "a3" }
    ]

    expect(droppedActions(items)).toBe(4)
  })

  it("leaves out what the journal shown has already, and deletions of what it has not", () => {
    const items = [
      { type: "post", events: [{ client_id: "c1", action_id: "a1" }] },
      { type: "post", events: [{ client_id: "c2", action_id: "a2" }] },
      { type: "delete", actionId: "a3" },
      { type: "delete", actionId: "a4" }
    ]

    expect(droppedActions(items, [{ client_id: "c1", action_id: "a1" }, { client_id: "c3", action_id: "a3" }])).toBe(2)
  })

  it("is zero for an empty queue", () => {
    expect(droppedActions([])).toBe(0)
  })
})

describe("clock", () => {
  it("shows hours and minutes in the browser's zone", () => {
    expect(clock("2026-12-02T15:00:00.000Z", options)).toBe("18:00")
  })

  it("pads the hour on the 24-hour clock", () => {
    expect(clock("2026-12-02T05:07:00.000Z", { ...options, timeZone: "UTC" })).toBe("05:07")
  })

  it("follows the 12-hour clock", () => {
    expect(clock("2026-12-02T15:00:00.000Z", { ...options, hour12: true, locale: "en" })).toBe("6:00 PM")
  })
})

describe("writerName", () => {
  it("names MafHost by its device", () => {
    expect(writerName(mafhost, texts)).toBe("MafHost «Pixel <8>»")
  })

  it("names a browser by its user", () => {
    expect(writerName(browser, texts)).toBe("Анна")
  })
})

describe("writerHtml", () => {
  const html = (view) => {
    document.body.innerHTML = writerHtml(view, texts, options)
    return document.body
  }

  it("is empty for the writer", () => {
    expect(writerHtml({ writer: browser, readOnly: false, lost: null, confirming: false }, texts, options)).toBe("")
  })

  describe("while MafHost leads", () => {
    const page = () => html({ writer: mafhost, readOnly: true, lost: null, confirming: false })

    it("says who leads and since when", () => {
      expect(page().querySelector(".lp-writer[role='status'] .lp-writer-title").textContent).toBe("API Pixel <8> (Mr. Wolf) с 18:00")
    })

    it("says the page only shows", () => {
      expect(page().querySelector(".lp-writer-hint").textContent).toBe("только просмотр")
    })

    it("offers to take over", () => {
      expect(page().querySelector("button.vm-btn.vm-btn--primary[data-writer='take_over']").textContent).toBe("Забрать игру")
    })

    it("shows a phone", () => {
      expect(page().querySelector(".lp-writer svg[aria-hidden='true'] rect")).not.toBeNull()
    })

    it("has no dialog", () => {
      expect(page().querySelector("[role='dialog']")).toBeNull()
    })

    it("is the banner alone", () => {
      expect([page().childElementCount, page().lastChild.nodeType]).toEqual([1, Node.ELEMENT_NODE])
    })
  })

  describe("while another browser leads", () => {
    it("names its user", () => {
      expect(html({ writer: browser, readOnly: true, lost: null, confirming: false }).querySelector(".lp-writer-title").textContent).toBe("WEB Анна с 17:58")
    })
  })

  describe("once the game is finished", () => {
    const page = (lost = null) => html({ writer: null, readOnly: true, finished: true, lost, confirming: false })

    it("says so in one plain banner", () => {
      expect(page().innerHTML).toBe(`<div class="lp-writer" role="status"><span class="lp-writer-title">${texts.take_over_finished}</span></div>`)
    })

    it("says nothing over the review", () => {
      expect(html({ writer: null, readOnly: true, finished: true, review: true, lost: null, confirming: false }).innerHTML).toBe("")
    })

    it("keeps the alert of a lost game over the review", () => {
      expect(html({ writer: null, readOnly: true, finished: true, review: true, lost: { writer: mafhost, dropped: 1 }, confirming: false }).querySelector(".lp-writer--lost")).not.toBeNull()
    })

    it("says so in the alert of a lost game, in place of the button", () => {
      expect([page({ writer: mafhost, dropped: 0 }).querySelector(".lp-writer--lost > .lp-writer-hint").textContent, page({ writer: mafhost, dropped: 0 }).querySelector("button")])
        .toEqual([texts.take_over_finished, null])
    })
  })

  describe("while confirming the take over", () => {
    const dialog = () => html({ writer: mafhost, readOnly: true, lost: null, confirming: true }).querySelector(".lp-dialog-backdrop [role='dialog'][aria-modal='true']")

    it("asks", () => {
      expect(dialog().querySelector("h2").textContent).toBe("Забрать игру?")
    })

    it("names who stops writing", () => {
      expect(dialog().querySelector("p").textContent).toBe("MafHost «Pixel <8>» перестанет записывать")
    })

    it("is labelled by its title", () => {
      expect(dialog().getAttribute("aria-labelledby")).toBe("lp-dialog-title")
    })

    it("offers to cancel and to confirm", () => {
      expect([...dialog().querySelectorAll("button")].map((button) => [button.className, button.dataset.writer, button.textContent]))
        .toEqual([["vm-btn vm-btn--ghost", "cancel", "Отмена"], ["vm-btn vm-btn--primary", "confirm", "Забрать игру"]])
    })
  })

  describe("while confirming the take over, before confirming", () => {
    const page = () => html({ writer: mafhost, readOnly: true, lost: null, confirming: true })

    it("is not busy", () => {
      expect([page().querySelector("[role='dialog']").hasAttribute("aria-busy"), page().querySelectorAll("button:disabled").length]).toEqual([false, 0])
    })

    it("shows no error", () => {
      expect([page().querySelector("[role='alert']"), page().querySelector("[role='dialog']").hasAttribute("aria-describedby")]).toEqual([null, false])
    })

    it("has no other attributes on the dialog and its buttons", () => {
      const names = (element) => [...element.attributes].map((attribute) => attribute.name)

      expect([names(page().querySelector("[role='dialog']")), ...[...page().querySelectorAll("[role='dialog'] button")].map(names)]).toEqual([
        ["class", "role", "aria-modal", "aria-labelledby", "tabindex"], ["type", "class", "data-writer"], ["type", "class", "data-writer"]
      ])
    })

    it("says nothing but the question and the buttons", () => {
      expect(page().querySelector("[role='dialog']").textContent.replace(/\s+/g, " ").trim()).toBe("Забрать игру? MafHost «Pixel <8>» перестанет записывать ОтменаЗабрать игру")
    })
  })

  describe("while taking over", () => {
    const page = () => html({ writer: mafhost, readOnly: true, lost: null, confirming: true, taking: true })
    const dialog = () => page().querySelector("[role='dialog']")
    const confirm = () => dialog().querySelector("[data-writer='confirm']")

    it("is busy", () => {
      expect(dialog().getAttribute("aria-busy")).toBe("true")
    })

    it("can take the focus", () => {
      expect(dialog().getAttribute("tabindex")).toBe("-1")
    })

    it("says it is taking over on the busy confirm button", () => {
      expect([confirm().textContent, confirm().disabled, confirm().getAttribute("aria-busy")]).toEqual(["Забираю игру…", true, "true"])
    })

    it("shows a spinner hidden from screen readers", () => {
      expect(confirm().querySelector(".vm-spinner").getAttribute("aria-hidden")).toBe("true")
    })

    it("disables cancel", () => {
      expect(dialog().querySelector("[data-writer='cancel']").disabled).toBe(true)
    })

    it("disables the take over in the banner", () => {
      expect(page().querySelector(".lp-writer [data-writer='take_over']").disabled).toBe(true)
    })

    it("shows no error", () => {
      expect(dialog().querySelector("[role='alert']")).toBeNull()
    })
  })

  describe("after a take over fails", () => {
    const page = (error) => html({ writer: mafhost, readOnly: true, lost: null, confirming: true, taking: false, error })
    const dialog = (error = "offline") => page(error).querySelector("[role='dialog']")

    it("says why in an alert above the buttons", () => {
      expect([...dialog().children].map((child) => child.className).slice(-2)).toEqual(["lp-dialog-error", "lp-dialog-actions"])
    })

    it("names the alert", () => {
      expect([dialog().querySelector(".lp-dialog-error").getAttribute("role"), dialog().querySelector(".lp-dialog-error").id]).toEqual(["alert", "lp-dialog-error"])
    })

    it("is described by the alert", () => {
      expect(dialog().getAttribute("aria-describedby")).toBe("lp-dialog-error")
    })

    it("shows the failure without announcing it again when told so", () => {
      const error = html({ writer: mafhost, readOnly: true, lost: null, confirming: true, error: "offline", announce: false }).querySelector(".lp-dialog-error")

      expect([[...error.attributes].map((attribute) => attribute.name), error.textContent]).toEqual([["id", "class"], "нет связи <offline>"])
    })

    it("escapes the text", () => {
      expect(dialog().querySelector(".lp-dialog-error").innerHTML).toBe("нет связи &lt;offline&gt;")
    })

    it("has a text for each failure", () => {
      expect(["finished", "failed", "unread"].map((error) => dialog(error).querySelector(".lp-dialog-error").textContent))
        .toEqual(["игра завершена", "сервер не дал", "протокол не загрузился"])
    })

    it("is not busy and offers to try again", () => {
      expect([dialog().hasAttribute("aria-busy"), [...dialog().querySelectorAll("button")].map((button) => [button.dataset.writer, button.disabled, button.textContent])])
        .toEqual([false, [["cancel", false, "Отмена"], ["confirm", false, "Забрать игру"]]])
    })

    it("offers only to cancel once the game is finished", () => {
      expect([[...dialog("finished").querySelectorAll("button")].map((button) => button.dataset.writer), dialog("finished").querySelector(".lp-dialog-actions").textContent])
        .toEqual([["cancel"], "Отмена"])
    })

    it("keeps the take over in the banner enabled", () => {
      expect(page("offline").querySelector(".lp-writer [data-writer='take_over']").disabled).toBe(false)
    })
  })

  describe("after losing the claim with unsent actions", () => {
    const page = () => html({ writer: mafhost, readOnly: true, lost: { writer: mafhost, dropped: 2 }, confirming: false })

    it("alerts who took over and when", () => {
      expect(page().querySelector(".lp-writer.lp-writer--lost[role='alert'] .lp-writer-title").textContent).toBe("Игру забрал MafHost «Pixel <8>» в 18:00")
    })

    it("says how many actions are dropped", () => {
      expect(page().querySelector(".lp-writer--lost .lp-writer-hint").textContent).toBe("2 действия")
    })

    it("offers to take it back", () => {
      expect(page().querySelector("button.vm-btn.vm-btn--danger[data-writer='take_over']").textContent).toBe("Забрать игру обратно")
    })

    it("disables taking it back while taking over", () => {
      expect(html({ writer: mafhost, readOnly: true, lost: { writer: mafhost, dropped: 2 }, confirming: true, taking: true }).querySelector(".lp-writer--lost [data-writer='take_over']").disabled).toBe(true)
    })

    it("shows no read-only banner besides", () => {
      expect(page().querySelectorAll(".lp-writer").length).toBe(1)
    })
  })

  describe("after another tab of this browser changed the journal", () => {
    const page = (confirming, here = true) => html({ writer: browser, readOnly: true, lost: { writer: browser, dropped: 1, here }, confirming })

    it("says so, not that the judge took the game from themselves", () => {
      expect([".lp-writer-title", ".lp-writer-hint", "button"].map((part) => page(false).querySelector(part).textContent)).toEqual(["Изменён в другой вкладке", "1 действие", "Продолжить"])
    })

    it("asks about going on in this tab", () => {
      expect(["h2", "p", "[data-writer='confirm']"].map((part) => page(true).querySelector(`[role='dialog'] ${part}`).textContent)).toEqual(["Продолжить здесь?", "В одной вкладке", "Продолжить запись"])
    })

    it("names the writer otherwise", () => {
      expect(page(false, false).querySelector(".lp-writer-title").textContent).toBe("Игру забрал Анна в 17:58")
    })
  })

  describe("after losing the claim with an empty queue", () => {
    it("says nothing about dropped actions", () => {
      expect(html({ writer: mafhost, readOnly: true, lost: { writer: mafhost, dropped: 0 }, confirming: false }).querySelector(".lp-writer-hint")).toBeNull()
    })

    it("says only who took the game and offers it back", () => {
      expect(html({ writer: mafhost, readOnly: true, lost: { writer: mafhost, dropped: 0 }, confirming: false }).textContent.replace(/\s+/g, " ").trim())
        .toBe("Игру забрал MafHost «Pixel <8>» в 18:00 Забрать игру обратно")
    })
  })

  describe("plural forms of the dropped actions", () => {
    const hint = (dropped, locale = "ru", forms = texts) => {
      document.body.innerHTML = writerHtml({ writer: mafhost, readOnly: true, lost: { writer: mafhost, dropped }, confirming: false }, forms, { ...options, locale })
      return document.querySelector(".lp-writer-hint").textContent
    }

    it("follows the locale", () => {
      expect([hint(1), hint(3), hint(5), hint(21), hint(2, "en")]).toEqual(["1 действие", "3 действия", "5 действий", "21 действие", "2 действия?"])
    })

    it("falls back to the other form when the texts lack the locale's form", () => {
      expect(hint(3, "ru", { ...texts, dropped_few: undefined })).toBe("3 действия?")
    })
  })

  describe("after losing the claim while confirming the take back", () => {
    it("shows the dialog for the new writer", () => {
      expect(html({ writer: mafhost, readOnly: true, lost: { writer: mafhost, dropped: 0 }, confirming: true }).querySelector("[role='dialog'] p").textContent)
        .toBe("MafHost «Pixel <8>» перестанет записывать")
    })
  })
})

describe("writerHtml when another tab of the browser records", () => {
  const html = (view) => {
    const box = document.createElement("div")
    box.innerHTML = writerHtml({ writer: browser, readOnly: true, elsewhere: true, ...view }, texts, options)
    return box
  }

  it("says so, not as an alert, and offers to go on here", () => {
    const box = html()

    expect([box.querySelector("[role='status'] .lp-writer-title").textContent, box.querySelector(".lp-writer-hint").textContent, box.querySelector("button").textContent, box.querySelector("button").dataset.writer, box.querySelector("button").disabled])
      .toEqual(["Перешла <в другую>", "только просмотр", "Продолжить", "here", false])
  })

  it("has no other attributes on the button", () => {
    expect(html().querySelector("button").getAttributeNames()).toEqual(["type", "class", "data-writer"])
  })

  it("turns the button off while it goes on", () => {
    expect(html({ taking: true }).querySelector("button").disabled).toBe(true)
  })

  it("alerts to the actions dropped as the storage did not take them, above the banner", () => {
    const box = html({ dropped: 2 })

    expect([box.firstElementChild.getAttribute("role"), box.firstElementChild.textContent.trim(), box.querySelector("button").dataset.writer]).toEqual(["alert", "2 действия", "here"])
  })

  it("alerts to them over a review too", () => {
    expect(html({ dropped: 1, finished: true, review: true }).textContent.trim()).toBe("1 действие")
  })

  it("says that a finished game is finished", () => {
    expect(html({ finished: true }).textContent.trim()).toBe("игра завершена")
  })

  it("tells of a loss first", () => {
    expect(html({ lost: { writer: mafhost, dropped: 0 } }).querySelector("[role='alert']")).not.toBeNull()
  })
})

describe("discardDialog", () => {
  const discardTexts = {
    cancel: "Отмена", discard: "Удалить записи", discard_title: "Удалить <записи>?", discard_confirm: "Удалить навсегда",
    discard_text_one: "%{count} действие", discard_text_few: "%{count} действия", discard_text_many: "%{count} действий", discard_text_other: "%{count} действия?"
  }
  const dialog = (count = 2, locale = "ru") => {
    document.body.innerHTML = discardDialog(count, discardTexts, locale)
    return document.querySelector(".lp-dialog-backdrop > .lp-dialog[role='dialog'][aria-modal='true']")
  }

  it("is named by its title and described by its text", () => {
    expect(["aria-labelledby", "aria-describedby"].map((name) => document.getElementById(dialog().getAttribute(name)).textContent)).toEqual(["Удалить <записи>?", "2 действия"])
  })

  it("offers the way out first and marks the deletion as dangerous", () => {
    expect([...dialog().querySelectorAll(".lp-dialog-actions button")].map((button) => [button.type, button.dataset.writer, button.textContent, button.classList.contains("vm-btn--danger")]))
      .toEqual([["button", "keep", "Отмена", false], ["button", "discard", "Удалить навсегда", true]])
  })

  it("counts the actions in the page's language", () => {
    expect([1, 5].map((count) => dialog(count).querySelector("p").textContent).concat(dialog(2, "en").querySelector("p").textContent)).toEqual(["1 действие", "5 действий", "2 действия?"])
  })
})
