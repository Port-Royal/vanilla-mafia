import { describe, expect, it } from "vitest"
import { decide, replay } from "../../../app/javascript/live_protocol/machine.js"
import { canDelete, digitOf, emptyUi, handleKey, keyCode, restorePlayers, rolesShown, stamp, undoGroup } from "../../../app/javascript/live_protocol/console.js"

const players = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((seat) => ({ seat, name: `И${seat}`, role_code: null }))
const key = (code, extra = {}) => ({ code, shift: false, ctrl: false, repeat: false, ...extra })

function session(actions = []) {
  const events = []
  actions.forEach((action) => {
    const result = decide(replay(players, events), action)
    expect(result.error).toBeNull()
    events.push(...result.events)
  })
  return replay(players, events)
}

const speech = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }])
const night = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }])
const press = (ui, state, ...codes) => codes.reduce((last, code) => handleKey(last.ui, state, key(code)), { ui })

describe("digitOf", () => {
  it.each([["Digit1", 1], ["Digit9", 9], ["Digit0", 10], ["Numpad3", 3], ["Numpad0", 10], ["KeyA", null], ["Enter", null]])("reads %s", (code, seat) => {
    expect(digitOf(code)).toBe(seat)
  })
})

describe("keys anywhere", () => {
  it("asks to undo on Ctrl+Z", () => {
    expect(handleKey(emptyUi(), speech(), key("KeyZ", { ctrl: true })).undo).toBe(true)
  })

  it("drops the move being typed and its player on Ctrl+Z", () => {
    const { ui } = handleKey(press(emptyUi(), speech(), "KeyO", "Digit9").ui, speech(), key("KeyZ", { ctrl: true }))

    expect([ui.pending, ui.actor]).toEqual([null, null])
  })

  it("ignores other Ctrl combinations", () => {
    expect(handleKey(emptyUi(), speech(), key("KeyS", { ctrl: true })).ui.pending).toBeNull()
  })

  it("opens roles while H is held", () => {
    expect(handleKey(emptyUi(), speech(), key("KeyH")).ui.reveal).toBe(true)
  })

  it("does nothing on a repeat of a held key", () => {
    const ui = emptyUi()

    expect(handleKey(ui, speech(), key("KeyH", { repeat: true }))).toEqual({ ui })
  })

  it("cancels the pending action on Esc", () => {
    expect(press(emptyUi(), speech(), "KeyS", "Escape").ui.pending).toBeNull()
  })

  it("hints when a number comes with no action", () => {
    expect(press(emptyUi(), speech(), "Digit3").hint).toBe("choose_action")
  })

  it("does nothing after the end of the game", () => {
    const over = session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "finish_game", result: "draw" }])

    expect(press(emptyUi(), over, "KeyF").ui.pending).toBeNull()
  })
})

describe("the roles step", () => {
  const roles = session([{ type: "finish_deal" }])

  it("collects seats", () => {
    expect(press(emptyUi(), roles, "Digit1", "Digit2").ui.marks).toEqual([1, 2])
  })

  it("takes a seat back when pressed again", () => {
    expect(press(emptyUi(), roles, "Digit1", "Digit1").ui.marks).toEqual([])
  })

  it("assigns the seats on Enter", () => {
    expect(press(emptyUi(), roles, "Digit1", "Digit2", "Digit3", "Digit4", "Enter").action).toEqual({ type: "assign_roles", seats: [1, 2, 3, 4] })
  })

  it("confirms the form's roles on Enter with no seats", () => {
    expect(press(emptyUi(), roles, "Enter").action).toEqual({ type: "assign_roles" })
  })

  it("clears the seats on Esc", () => {
    expect(press(emptyUi(), roles, "Digit1", "Escape").ui.marks).toEqual([])
  })
})

describe("the deal", () => {
  const deal = replay(players, [])

  it.each([["KeyS", "static"], ["KeyD", "dynamic"]])("%s sets the mode", (code, mode) => {
    expect(press(emptyUi(), deal, code).ui.deal.mode).toBe(mode)
  })

  it("switches the mode off when pressed again", () => {
    expect(press(emptyUi(), deal, "KeyS", "KeyS").ui.deal.mode).toBeNull()
  })

  it("a number sets the claimed sheriff", () => {
    expect(press(emptyUi(), deal, "Digit5").ui.deal.sheriff).toBe(5)
  })

  it("the same number clears it", () => {
    expect(press(emptyUi(), deal, "Digit5", "Digit5").ui.deal.sheriff).toBeNull()
  })

  it("W puts the cursor in the text field", () => {
    expect(press(emptyUi(), deal, "KeyW").focus).toBe("deal_text")
  })

  it("Enter finishes the deal", () => {
    const ui = { ...press(emptyUi(), deal, "KeyD", "Digit5").ui }
    ui.deal = { ...ui.deal, text: "план" }

    expect(handleKey(ui, deal, key("Enter")).action).toEqual({ type: "finish_deal", mode: "dynamic", seats: [5], text: "план" })
  })

  it("Enter with nothing filled in sends no seats", () => {
    expect(press(emptyUi(), deal, "Enter").action).toEqual({ type: "finish_deal", mode: null, seats: [], text: null })
  })
})

describe("the speech", () => {
  it.each([["KeyS", "suspect"], ["KeyR", "red"], ["KeyT", "team"], ["KeyC", "check_request"]])("%s takes several seats and Enter saves", (code, type) => {
    expect(press(emptyUi(), speech(), code, "Digit2", "Digit0", "Enter").action).toEqual({ type, seats: [2, 10] })
  })

  it("takes a seat back when pressed again", () => {
    expect(press(emptyUi(), speech(), "KeyS", "Digit2", "Digit2").ui.pending.seats).toEqual([])
  })

  it("Enter with no seats just closes the action", () => {
    const done = press(emptyUi(), speech(), "KeyS", "Enter")

    expect([done.action, done.ui.pending]).toEqual([undefined, null])
  })

  it("N saves at once on one number", () => {
    expect(press(emptyUi(), speech(), "KeyN", "Digit5").action).toEqual({ type: "nominate", seats: [5] })
  })

  it("closes the action after saving", () => {
    expect(press(emptyUi(), speech(), "KeyN", "Digit5").ui.pending).toBeNull()
  })

  it("Shift+N cancels a nomination", () => {
    const state = speech()
    const opened = handleKey(emptyUi(), state, key("KeyN", { shift: true }))

    expect(handleKey(opened.ui, state, key("Digit5")).action).toEqual({ type: "cancel_nomination", seats: [5] })
  })

  it("M opens a text field", () => {
    const opened = press(emptyUi(), speech(), "KeyM")

    expect([opened.ui.pending.type, opened.focus]).toEqual(["note", "pending_text"])
  })

  it("closes the note on Enter without sending it when seats were pressed outside the text field", () => {
    expect(press(emptyUi(), speech(), "KeyM", "Digit5", "Enter")).toEqual({ ui: emptyUi() })
  })

  it("Space moves on", () => {
    expect(press(emptyUi(), speech(), "Space").action).toEqual({ type: "next_speaker" })
  })

  it("V goes to the vote", () => {
    expect(press(emptyUi(), speech(), "KeyV").action).toEqual({ type: "start_vote" })
  })
})

describe("a move by another player on the speech", () => {
  const withActor = () => press(emptyUi(), speech(), "KeyA", "Digit9")

  it("A opens the choice of the actor", () => {
    expect(press(emptyUi(), speech(), "KeyA").ui.pending).toEqual({ type: "actor", mode: "actor", seats: [] })
  })

  it("A and a number name the actor", () => {
    expect([withActor().ui.actor, withActor().ui.pending]).toEqual([9, null])
  })

  it("starts with no actor", () => {
    expect(emptyUi().actor).toBeNull()
  })

  it.each([["KeyS", "suspect"], ["KeyR", "red"], ["KeyT", "team"], ["KeyC", "check_request"]])("%s goes with the actor", (code, type) => {
    expect(press(withActor().ui, speech(), code, "Digit7", "Enter").action).toEqual({ type, seats: [7], actor: 9 })
  })

  it("clears the actor after the move", () => {
    expect(press(withActor().ui, speech(), "KeyC", "Digit7", "Enter").ui.actor).toBeNull()
  })

  it("leaves a nomination to the speaker", () => {
    const done = press(withActor().ui, speech(), "KeyN", "Digit5")

    expect([done.action, done.ui.actor]).toEqual([{ type: "nominate", seats: [5] }, null])
  })

  it("the same number again takes the actor back", () => {
    expect(press(withActor().ui, speech(), "KeyA", "Digit9").ui.actor).toBeNull()
  })

  it("another number replaces the actor", () => {
    expect(press(withActor().ui, speech(), "KeyA", "Digit2").ui.actor).toBe(2)
  })

  it("Esc takes the actor back", () => {
    expect(press(withActor().ui, speech(), "Escape").ui.actor).toBeNull()
  })

  it("Enter closes the choice with no actor", () => {
    const closed = press(emptyUi(), speech(), "KeyA", "Enter").ui

    expect([closed.pending, closed.actor]).toEqual([null, null])
  })

  it("ignores another key while choosing", () => {
    const opened = press(emptyUi(), speech(), "KeyA").ui

    expect(handleKey(opened, speech(), key("KeyJ"))).toEqual({ ui: opened })
  })

  it("hints at a player who left the table", () => {
    const state = session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "remove_player", seats: [9] }])
    const opened = press(emptyUi(), state, "KeyA").ui

    expect(handleKey(opened, state, key("Digit9"))).toEqual({ ui: opened, hint: "not_alive" })
  })

  it("hints at an empty seat", () => {
    const state = replay(players.slice(0, 5), [])
    const opened = { ...emptyUi(), pending: { type: "actor", mode: "actor", seats: [] } }

    expect(handleKey(opened, { ...state, stage: "speech" }, key("Digit9"))).toEqual({ ui: opened, hint: "seat_empty" })
  })
})

describe("a claim", () => {
  it.each([["KeyS", "sheriff"], ["KeyD", "don"]])("O and %s claim the role", (code, role) => {
    expect(press(emptyUi(), speech(), "KeyO", code).action).toEqual({ type: "claim", role })
  })

  it("goes with the actor", () => {
    expect(press(emptyUi(), speech(), "KeyA", "Digit9", "KeyO", "KeyS").action).toEqual({ type: "claim", role: "sheriff", actor: 9 })
  })

  it("O opens the choice of the role", () => {
    expect(press(emptyUi(), speech(), "KeyO").ui.pending).toEqual({ type: "claim", mode: "role", seats: [] })
  })

  it("waits for a role", () => {
    const opened = press(emptyUi(), speech(), "KeyO").ui

    expect([opened.pending.mode, handleKey(opened, speech(), key("KeyJ"))]).toEqual(["role", { ui: opened }])
  })

  it("a number before the role names the player who claims", () => {
    expect(press(emptyUi(), speech(), "KeyO", "Digit9", "KeyD").action).toEqual({ type: "claim", role: "don", actor: 9 })
  })

  it("keeps the claim open once its player is named", () => {
    expect(press(emptyUi(), speech(), "KeyO", "Digit9").ui.pending).toEqual({ type: "claim", mode: "role", seats: [] })
  })

  it("Enter closes it", () => {
    expect(press(emptyUi(), speech(), "KeyO", "Enter").ui.pending).toBeNull()
  })
})

describe("a shown check", () => {
  it("P takes a seat and a result each, Enter saves", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "Digit3", "KeyM", "Enter").action)
      .toEqual({ type: "shown_check", checks: [{ seat: 5, result: "red" }, { seat: 3, result: "black" }] })
  })

  it("takes the don's results", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit4", "KeyS", "Digit0", "KeyN", "Enter").action.checks)
      .toEqual([{ seat: 4, result: "sheriff" }, { seat: 10, result: "not_sheriff" }])
  })

  it("goes with the actor", () => {
    expect(press(emptyUi(), speech(), "KeyA", "Digit9", "KeyP", "Digit5", "KeyR", "Enter").action.actor).toBe(9)
  })

  it("P opens an empty list of checks", () => {
    expect(press(emptyUi(), speech(), "KeyP").ui.pending).toEqual({ type: "shown_check", mode: "checks", seats: [], checks: [], seat: null })
  })

  it("marks a seat shown again once", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "Digit3", "KeyM", "Digit5").ui.pending.seats).toEqual([3, 5])
  })

  it("marks the shown seats once their results are in", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "Digit3", "KeyM").ui.pending.seats).toEqual([5, 3])
  })

  it("a seat shown again changes its result", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "Digit5", "KeyM").ui.pending.checks).toEqual([{ seat: 5, result: "black" }])
  })

  it("marks the shown seats and the one waiting for a result", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "Digit3").ui.pending.seats).toEqual([5, 3])
  })

  it("hints at a result with no seat", () => {
    const opened = press(emptyUi(), speech(), "KeyP").ui

    expect(handleKey(opened, speech(), key("KeyR"))).toEqual({ ui: opened, hint: "choose_seat" })
  })

  it("ignores another key", () => {
    const opened = press(emptyUi(), speech(), "KeyP", "Digit5").ui

    expect(handleKey(opened, speech(), key("KeyJ"))).toEqual({ ui: opened })
  })

  it("hints at an empty seat as it is typed", () => {
    const state = { ...replay(players.slice(0, 5), []), stage: "speech", speaker: 1 }
    const opened = press(emptyUi(), state, "KeyP").ui

    expect(handleKey(opened, state, key("Digit9"))).toEqual({ ui: opened, hint: "seat_empty" })
  })

  it("hints at the speaker's own seat as it is typed", () => {
    const opened = press(emptyUi(), speech(), "KeyP").ui

    expect(handleKey(opened, speech(), key(`Digit${speech().speaker}`))).toEqual({ ui: opened, hint: "own_check" })
  })

  it("hints at the actor's own seat as it is typed", () => {
    const opened = press(emptyUi(), speech(), "KeyA", "Digit9", "KeyP").ui

    expect(handleKey(opened, speech(), key("Digit9"))).toEqual({ ui: opened, hint: "own_check" })
  })

  it("takes the speaker's seat from another player", () => {
    expect(press(emptyUi(), speech(), "KeyA", "Digit9", "KeyP", `Digit${speech().speaker}`).ui.pending.seat).toBe(speech().speaker)
  })

  it("keeps a seat typed without a result on Enter", () => {
    const opened = press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "Digit3").ui

    expect(handleKey(opened, speech(), key("Enter"))).toEqual({ ui: opened, hint: "result_required" })
  })

  it("Enter with nothing typed closes it", () => {
    const done = press(emptyUi(), speech(), "KeyP", "Enter")

    expect([done.action, done.ui.pending]).toEqual([undefined, null])
  })
})

describe("a move typed first and its player named after", () => {
  const removed = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "remove_player", seats: [9] }])

  it("A in a move waits for its player", () => {
    expect(press(emptyUi(), speech(), "KeyS", "KeyA").ui.pending).toEqual({ type: "suspect", mode: "multi", seats: [], actorPick: true })
  })

  it("A again stops waiting", () => {
    expect(press(emptyUi(), speech(), "KeyS", "KeyA", "KeyA").ui.pending).toEqual({ type: "suspect", mode: "multi", seats: [] })
  })

  it.each([["KeyS", "suspect"], ["KeyR", "red"], ["KeyT", "team"], ["KeyC", "check_request"]])("%s, A and a number give the move to that player", (code, type) => {
    expect(press(emptyUi(), speech(), code, "KeyA", "Digit9", "Digit7", "Enter").action).toEqual({ type, seats: [7], actor: 9 })
  })

  it("takes the number after A as the player, not a target", () => {
    const { ui } = press(emptyUi(), speech(), "KeyS", "Digit3", "KeyA", "Digit9")

    expect([ui.actor, ui.pending]).toEqual([9, { type: "suspect", mode: "multi", seats: [3] }])
  })

  it("the speaker's seat gives the move back to the speaker", () => {
    expect(press(emptyUi(), speech(), "KeyS", "KeyA", "Digit9", "KeyA", `Digit${speech().speaker}`).ui.actor).toBeNull()
  })

  it("the same number again gives the move back to the speaker", () => {
    expect(press(emptyUi(), speech(), "KeyS", "KeyA", "Digit9", "KeyA", "Digit9").ui.actor).toBeNull()
  })

  it("another number replaces the player", () => {
    expect(press(emptyUi(), speech(), "KeyS", "KeyA", "Digit9", "KeyA", "Digit2").ui.actor).toBe(2)
  })

  it("names a player already among the seats of a list", () => {
    expect(press(emptyUi(), speech(), "KeyT", "Digit9", "KeyA", "Digit9", "Enter").action).toEqual({ type: "team", seats: [9], actor: 9 })
  })

  it("names the player of a shown check before its seats", () => {
    expect(press(emptyUi(), speech(), "KeyP", "KeyA", "Digit9", "Digit5", "KeyR", "Enter").action)
      .toEqual({ type: "shown_check", checks: [{ seat: 5, result: "red" }], actor: 9 })
  })

  it("names the player of a shown check after its seats", () => {
    expect(press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "KeyA", "Digit9", "Enter").action.actor).toBe(9)
  })

  it("lets the speaker be a shown seat of another player", () => {
    expect(press(emptyUi(), speech(), "KeyP", "KeyA", "Digit9", `Digit${speech().speaker}`, "KeyR", "Enter").action.checks)
      .toEqual([{ seat: speech().speaker, result: "red" }])
  })

  it("hints at a player whose check is already shown", () => {
    const opened = press(emptyUi(), speech(), "KeyP", "Digit5", "KeyR", "KeyA").ui

    expect(handleKey(opened, speech(), key("Digit5"))).toEqual({ ui: opened, hint: "own_check" })
  })

  it("hints at a player whose check waits for a result", () => {
    const opened = press(emptyUi(), speech(), "KeyP", "Digit5", "KeyA").ui

    expect(handleKey(opened, speech(), key("Digit5"))).toEqual({ ui: opened, hint: "own_check" })
  })

  it("hints at a player who left the table", () => {
    const opened = press(emptyUi(), removed(), "KeyO").ui

    expect(handleKey(opened, removed(), key("Digit9"))).toEqual({ ui: opened, hint: "not_alive" })
  })

  it("hints at an empty seat", () => {
    const state = { ...replay(players.slice(0, 5), []), stage: "speech", speaker: 1 }
    const opened = press(emptyUi(), state, "KeyS", "KeyA").ui

    expect(handleKey(opened, state, key("Digit9"))).toEqual({ ui: opened, hint: "seat_empty" })
  })

  it("keeps A for its own choice while a nomination is typed", () => {
    const opened = press(emptyUi(), speech(), "KeyN").ui

    expect(handleKey(opened, speech(), key("KeyA"))).toEqual({ ui: opened })
  })

  it("Esc forgets the player with the move", () => {
    const { ui } = press(emptyUi(), speech(), "KeyO", "Digit9", "Escape")

    expect([ui.actor, ui.pending]).toEqual([null, null])
  })

  it("refuses to give a shown check back to a speaker shown in it", () => {
    const opened = press(emptyUi(), speech(), "KeyP", "KeyA", "Digit9", `Digit${speech().speaker}`, "KeyR", "KeyA").ui

    expect(handleKey(opened, speech(), key("Digit9"))).toEqual({ ui: opened, hint: "own_check" })
  })

  it("refuses the speaker's seat as the player of a check that shows the speaker", () => {
    const opened = press(emptyUi(), speech(), "KeyP", "KeyA", "Digit9", `Digit${speech().speaker}`, "KeyR", "KeyA").ui

    expect(handleKey(opened, speech(), key(`Digit${speech().speaker}`))).toEqual({ ui: opened, hint: "own_check" })
  })

  it.each([
    ["a claim closed with Enter", ["KeyO", "Digit9", "Enter"]],
    ["a list closed with no seats", ["KeyS", "KeyA", "Digit9", "Enter"]],
    ["a shown check closed with no checks", ["KeyP", "KeyA", "Digit9", "Enter"]]
  ])("forgets the player of %s", (_name, codes) => {
    const { ui } = press(emptyUi(), speech(), ...codes)

    expect([ui.pending, ui.actor]).toEqual([null, null])
  })

  it("forgets the player named before a move that is closed unsaved", () => {
    expect(press(emptyUi(), speech(), "KeyA", "Digit9", "KeyO", "Enter").ui.actor).toBeNull()
  })

  it("keeps the player named before a nomination closed unsaved", () => {
    expect(press(emptyUi(), speech(), "KeyA", "Digit9", "KeyN", "Enter").ui.actor).toBe(9)
  })

  it("clears the player once the move is saved", () => {
    expect(press(emptyUi(), speech(), "KeyO", "Digit9", "KeyS").ui.actor).toBeNull()
  })
})

describe("sanctions", () => {
  it.each([["KeyF", "foul"], ["KeyG", "tech"], ["KeyX", "remove_player"]])("%s applies to a number at once", (code, type) => {
    expect(press(emptyUi(), speech(), code, "Digit5").action).toEqual({ type, seats: [5] })
  })

  it("Enter applies to the speaker", () => {
    expect(press(emptyUi(), speech(), "KeyF", "Enter").action).toEqual({ type: "foul", seats: [] })
  })

  it.each([["KeyF", "cancel_foul"], ["KeyG", "cancel_tech"]])("Shift+%s cancels", (code, type) => {
    const state = speech()
    const opened = handleKey(emptyUi(), state, key(code, { shift: true }))

    expect(handleKey(opened.ui, state, key("Digit5")).action).toEqual({ type, seats: [5] })
  })

  it("is available at night", () => {
    expect(press(emptyUi(), night(), "KeyF").ui.pending.type).toBe("foul")
  })

  it("is not available during the deal", () => {
    expect(press(emptyUi(), replay(players, []), "KeyX").ui.pending).toBeNull()
  })
})

describe("the vote", () => {
  const voting = () => session([
    { type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] },
    { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }
  ])

  it("marks voters", () => {
    expect(press(emptyUi(), voting(), "Digit1", "Digit2").ui.marks).toEqual([1, 2])
  })

  it("unmarks a voter pressed again", () => {
    expect(press(emptyUi(), voting(), "Digit1", "Digit1").ui.marks).toEqual([])
  })

  it("Enter sends the marks and clears them", () => {
    const done = press(emptyUi(), voting(), "Digit1", "Enter")

    expect([done.action, done.ui.marks]).toEqual([{ type: "vote_for", seats: [1] }, []])
  })

  it("does not close the vote on the last mark", () => {
    expect(press(emptyUi(), voting(), "Digit1").action).toBeUndefined()
  })

  describe("after a player left the table", () => {
    const decided = () => session([
      { type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] },
      { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] },
      { type: "next_speaker" }, { type: "nominate", seats: [7] }, { type: "start_vote" },
      { type: "vote_for", seats: [1, 2, 3, 4, 5, 6] }, { type: "remove_player", seats: [10] }
    ])

    it("does not mark a player who left", () => {
      expect(press(emptyUi(), decided(), "Digit0").ui.marks).toEqual([])
    })

    it("says why a player who left cannot vote", () => {
      expect(press(emptyUi(), decided(), "Digit0").hint).toBe("not_alive")
    })

    it("does not mark a player who already voted", () => {
      expect(press(emptyUi(), decided(), "Digit1").ui.marks).toEqual([])
    })

    it("says why a player who voted cannot vote again", () => {
      expect(press(emptyUi(), decided(), "Digit1").hint).toBe("already_voted")
    })

    it("still marks a player who has not voted", () => {
      expect(press(emptyUi(), decided(), "Digit7").ui.marks).toEqual([7])
    })
  })
})

describe("the night", () => {
  const donStep = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }, { type: "shoot", seats: [5] }])

  it("a number shoots", () => {
    expect(press(emptyUi(), night(), "Digit5").action).toEqual({ type: "shoot", seats: [5] })
  })

  it("M switches to the miss", () => {
    expect(press(emptyUi(), night(), "KeyM").ui.miss).toBe(true)
  })

  it("a number then records a shooter's target", () => {
    expect(press(emptyUi(), night(), "KeyM", "Digit5").action).toEqual({ type: "miss_shot", seats: [5] })
  })

  it("minus is no shot", () => {
    expect(press(emptyUi(), night(), "KeyM", "Minus").action).toEqual({ type: "miss_shot", miss: "no_shot" })
  })

  it("T is a tactical miss", () => {
    expect(press(emptyUi(), night(), "KeyM", "KeyT").action).toEqual({ type: "miss_shot", miss: "tactical" })
  })

  it("keeps the miss mode between shooters", () => {
    const state = session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }, { type: "miss_shot", miss: "no_shot" }])

    expect(press(emptyUi(), state, "Digit5").action).toEqual({ type: "miss_shot", seats: [5] })
  })

  it("a number checks for the don", () => {
    expect(press(emptyUi(), donStep(), "Digit2").action).toEqual({ type: "don_check", seats: [2] })
  })

  it("Enter skips the don's check", () => {
    expect(press(emptyUi(), donStep(), "Enter").action).toEqual({ type: "don_check", seats: [] })
  })

  it("a number checks for the sheriff", () => {
    const state = session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }])

    expect(press(emptyUi(), state, "Digit3").action).toEqual({ type: "sheriff_check", seats: [3] })
  })
})

describe("the best move and the will", () => {
  const bestMove = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }])
  const leaving = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }, { type: "best_move" }])

  it("collects numbers", () => {
    expect(press(emptyUi(), bestMove(), "Digit1", "Digit3").ui.marks).toEqual([1, 3])
  })

  it("saves on the third number", () => {
    const done = press(emptyUi(), bestMove(), "Digit1", "Digit3", "Digit4")

    expect([done.action, done.ui.marks]).toEqual([{ type: "best_move", seats: [1, 3, 4] }, []])
  })

  it("Enter with no numbers declines", () => {
    expect(press(emptyUi(), bestMove(), "Enter").action).toEqual({ type: "best_move", seats: [] })
  })

  it("Enter with some numbers waits for the rest", () => {
    expect(press(emptyUi(), bestMove(), "Digit1", "Enter").action).toBeUndefined()
  })

  it("starts with an empty will", () => {
    expect(emptyUi().will).toEqual({ text: "", sheriff: null, wheel: null, red: [], black: [] })
  })

  it("Enter saves a typed will and keeps it until the machine takes it", () => {
    const done = handleKey({ ...emptyUi(), will: { ...emptyUi().will, text: "план" } }, leaving(), key("Enter"))

    expect([done.action, done.ui.will.text]).toEqual([{ type: "will", ...emptyUi().will, text: "план" }, "план"])
  })

  it("Enter on an empty will moves on", () => {
    expect(press(emptyUi(), leaving(), "Enter").action).toEqual({ type: "finish_leaving" })
  })

  it("Space moves on too", () => {
    expect(press(emptyUi(), leaving(), "Space").action).toEqual({ type: "finish_leaving" })
  })

  it("Space moves on from a will that was not saved", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Digit9", "Space").action).toEqual({ type: "finish_leaving" })
  })

  it("Enter on a will of blank text moves on", () => {
    expect(handleKey({ ...emptyUi(), will: { ...emptyUi().will, text: "  " } }, leaving(), key("Enter")).action).toEqual({ type: "finish_leaving" })
  })

  it("other keys keep a will put together", () => {
    const done = press(emptyUi(), leaving(), "KeyS", "Digit9", "KeyA")

    expect([done.action, done.ui.will.sheriff]).toEqual([undefined, 9])
  })

  it("S opens the sheriff of the will with no seat picked", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Digit9", "KeyS").ui.pending).toEqual({ type: "will_sheriff", mode: "one", seats: [], will: "sheriff" })
  })

  it("S and a seat name the sheriff", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Digit9").ui).toMatchObject({ pending: null, will: { sheriff: 9 } })
  })

  it("W and a seat leave the wheel", () => {
    expect(press(emptyUi(), leaving(), "KeyW", "Digit0").ui).toMatchObject({ pending: null, will: { wheel: 10 } })
  })

  it("the same seat again takes the sheriff back", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Digit9", "KeyS", "Digit9").ui.will.sheriff).toBeNull()
  })

  it("another seat replaces the wheel", () => {
    expect(press(emptyUi(), leaving(), "KeyW", "Digit8", "KeyW", "Digit7").ui.will.wheel).toBe(7)
  })

  it("R opens the red seats of the will", () => {
    expect(press(emptyUi(), leaving(), "KeyR").ui.pending).toEqual({ type: "will_red", mode: "multi", seats: [], will: "red" })
  })

  it("R, seats and Enter list the red seats", () => {
    expect(press(emptyUi(), leaving(), "KeyR", "Digit2", "Digit3", "Enter").ui).toMatchObject({ pending: null, will: { red: [2, 3] } })
  })

  it("M, seats and Enter list the black seats", () => {
    expect(press(emptyUi(), leaving(), "KeyM", "Digit4", "Digit6", "Digit4", "Enter").ui.will.black).toEqual([6])
  })

  it("R opens with the red seats already listed", () => {
    expect(press(emptyUi(), leaving(), "KeyR", "Digit2", "Enter", "KeyR").ui.pending.seats).toEqual([2])
  })

  it("R and Enter with no seats clear the red seats", () => {
    expect(press(emptyUi(), leaving(), "KeyR", "Digit2", "Enter", "KeyR", "Digit2", "Enter").ui.will.red).toEqual([])
  })

  it("a seat listed black moves out of the red seats", () => {
    expect(press(emptyUi(), leaving(), "KeyR", "Digit2", "Digit3", "Enter", "KeyM", "Digit3", "Enter").ui.will).toMatchObject({ red: [2], black: [3] })
  })

  it("a seat listed red moves out of the black seats", () => {
    expect(press(emptyUi(), leaving(), "KeyM", "Digit2", "Digit3", "Enter", "KeyR", "Digit2", "Enter").ui.will).toMatchObject({ red: [2], black: [3] })
  })

  it("the sheriff stays when the red seats change", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Digit2", "KeyR", "Digit2", "Enter").ui.will).toMatchObject({ sheriff: 2, red: [2] })
  })

  it("other keys wait in a will part", () => {
    expect(press(emptyUi(), leaving(), "KeyR", "Digit2", "KeyA").ui.pending.seats).toEqual([2])
  })

  it("Enter cancels the sheriff with no seat", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Enter").ui).toMatchObject({ pending: null, will: { sheriff: null } })
  })

  it("Enter after a will part saves the will", () => {
    expect(press(emptyUi(), leaving(), "KeyS", "Digit9", "KeyR", "Digit2", "Enter", "Enter").action)
      .toEqual({ type: "will", text: "", sheriff: 9, wheel: null, red: [2], black: [] })
  })

  it("refuses the leaving player in the will", () => {
    const done = press(emptyUi(), leaving(), "KeyS", "Digit5")

    expect([done.hint, done.ui.pending.will, done.ui.will.sheriff]).toEqual(["own_seat", "sheriff", null])
  })

  it("refuses an empty seat in the will", () => {
    const state = leaving()
    state.players[7] = undefined
    const done = press(emptyUi(), state, "KeyR", "Digit7")

    expect([done.hint, done.ui.pending.seats]).toEqual(["seat_empty", []])
  })

  it("T goes to the text of the will", () => {
    expect(press(emptyUi(), leaving(), "KeyT").focus).toBe("will_text")
  })

  it("B does not open a best move in the leaving speech", () => {
    expect(press(emptyUi(), leaving(), "KeyB").ui.pending).toBeNull()
  })
})

describe("finishing the game", () => {
  it("Q writes the pending result", () => {
    const state = { ...speech(), pendingResult: "peace_victory" }

    expect(press(emptyUi(), state, "KeyQ").action).toEqual({ type: "finish_game" })
  })

  it("Q does nothing with no result", () => {
    expect(press(emptyUi(), speech(), "KeyQ").action).toBeUndefined()
  })

  it("Shift+D marks a draw", () => {
    expect(handleKey(emptyUi(), speech(), key("KeyD", { shift: true })).action).toEqual({ type: "finish_game", result: "draw" })
  })
})

describe("rolesShown", () => {
  const ui = emptyUi()
  const killed = session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }])

  it.each([
    ["the deal", replay(players, []), true],
    ["the roles step", session([{ type: "finish_deal" }]), true],
    ["the speech", speech(), false],
    ["the night", night(), true],
    ["the best move", killed, false]
  ])("in %s", (_name, state, shown) => {
    expect(rolesShown(state, ui)).toBe(shown)
  })

  it("shows them while H is held", () => {
    expect(rolesShown(speech(), { ...ui, reveal: true })).toBe(true)
  })

  it("shows them once a result is known", () => {
    expect(rolesShown({ ...speech(), pendingResult: "draw" }, ui)).toBe(true)
  })

  it("shows them after the game", () => {
    expect(rolesShown({ ...speech(), stage: "finished" }, ui)).toBe(true)
  })
})

describe("stamp", () => {
  it("gives each event its own id and the group one action id", () => {
    let next = 0
    const stamped = stamp([{ kind: "a" }, { kind: "b" }], () => `id${next += 1}`)

    expect(stamped).toEqual([{ kind: "a", client_id: "id2", action_id: "id1" }, { kind: "b", client_id: "id3", action_id: "id1" }])
  })
})

describe("undoGroup", () => {
  it("takes the last action off with its whole group", () => {
    const events = [{ action_id: "a" }, { action_id: "b" }, { action_id: "b" }]

    expect(undoGroup(events)).toEqual({ actionId: "b", removed: [{ action_id: "b" }, { action_id: "b" }], kept: [{ action_id: "a" }] })
  })

  it("takes off every check of a shown check together", () => {
    const events = [{ action_id: "a", kind: "speaker" }, { action_id: "b", kind: "shown_check" }, { action_id: "b", kind: "shown_check" }]

    expect(undoGroup(events).removed.map((event) => event.kind)).toEqual(["shown_check", "shown_check"])
  })

  it("has nothing to do on an empty journal", () => {
    expect(undoGroup([])).toBeNull()
  })
})

describe("canDelete", () => {
  const event = (action_id, kind, day_number = 1) => ({ action_id, kind, day_number })

  it("allows the last action of any kind", () => {
    expect(canDelete([event("a", "note"), event("b", "foul")], "b")).toBe(true)
  })

  it("refuses a middle action other events depend on", () => {
    expect(canDelete([event("a", "foul"), event("b", "note")], "a")).toBe(false)
  })

  it.each(["suspect", "red", "team", "check_request", "claim", "shown_check", "note", "will", "best_move"])("allows a middle %s", (kind) => {
    expect(canDelete([event("a", kind), event("b", "foul")], "a")).toBe(true)
  })

  it("allows a middle shown check of several seats", () => {
    expect(canDelete([event("a", "shown_check"), event("a", "shown_check"), event("b", "foul")], "a")).toBe(true)
  })

  it("refuses when part of a middle group depends", () => {
    expect(canDelete([event("a", "note"), event("a", "foul"), event("b", "note")], "a")).toBe(false)
  })

  it("allows a nomination while its day has no votes", () => {
    expect(canDelete([event("a", "nominate", 2), event("b", "vote", 1)], "a")).toBe(true)
  })

  it("refuses a nomination once its day has votes", () => {
    expect(canDelete([event("a", "nominate", 2), event("b", "vote", 2)], "a")).toBe(false)
  })

  it("does not take another kind of event for a vote", () => {
    expect(canDelete([event("a", "nominate", 2), event("b", "foul", 2)], "a")).toBe(true)
  })
})

describe("restorePlayers", () => {
  const before = [{ seat: 1, role_code: "don" }, { seat: 2, role_code: "peace" }]

  it("brings back the roles the removed event replaced", () => {
    const removed = [{ kind: "roles", metadata: { roles: {}, previous_roles: { 1: "peace", 2: null } } }]

    expect(restorePlayers(before, removed)).toEqual([{ seat: 1, role_code: "peace" }, { seat: 2, role_code: null }])
  })

  it("leaves the players alone for other events", () => {
    expect(restorePlayers(before, [{ kind: "note", metadata: {} }])).toEqual(before)
  })

  it("leaves a seat alone when the event does not name it", () => {
    const removed = [{ kind: "roles", metadata: { roles: {}, previous_roles: { 1: "peace" } } }]

    expect(restorePlayers(before, removed)[1]).toEqual({ seat: 2, role_code: "peace" })
  })
})

describe("keys with no meaning", () => {
  const base = [{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
  const toBest = [...base, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }]
  const stages = {
    deal: [],
    roles: [{ type: "finish_deal" }],
    speech: base,
    vote: [...base, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }],
    night_shot: [...base, { type: "start_vote" }],
    night_miss: [...base, { type: "start_vote" }, { type: "miss_shot", miss: "no_shot" }],
    night_don: [...base, { type: "start_vote" }, { type: "shoot", seats: [5] }],
    night_sheriff: [...base, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }],
    best_move: toBest,
    leaving: [...toBest, { type: "best_move" }]
  }

  it.each(Object.entries(stages))("%s ignores them", (_stage, actions) => {
    const ui = emptyUi()

    expect(handleKey(ui, session(actions), key("KeyJ"))).toEqual({ ui })
  })

  it("the speech ignores other shifted keys", () => {
    const ui = emptyUi()

    expect(handleKey(ui, speech(), key("KeyJ", { shift: true }))).toEqual({ ui })
  })

  it("Ctrl with another key returns the ui", () => {
    const ui = emptyUi()

    expect(handleKey(ui, speech(), key("KeyJ", { ctrl: true }))).toEqual({ ui })
  })

  it("a pending action ignores them", () => {
    const opened = press(emptyUi(), speech(), "KeyS").ui

    expect(handleKey(opened, speech(), key("KeyJ"))).toEqual({ ui: opened })
  })

  it("hints at a number in the leaving speech", () => {
    const state = session(stages.leaving)
    const ui = emptyUi()

    expect(handleKey(ui, state, key("Digit3"))).toEqual({ ui, hint: "choose_action" })
  })

  it("the note is a text mode", () => {
    expect(press(emptyUi(), speech(), "KeyM").ui.pending.mode).toBe("text")
  })

  it("the note closes on Enter with nothing typed", () => {
    expect(press(emptyUi(), speech(), "KeyN", "Enter").ui.pending).toBeNull()
  })

  it("keeps other seats when one is taken back", () => {
    expect(press(emptyUi(), session([{ type: "finish_deal" }]), "Digit1", "Digit2", "Digit1").ui.marks).toEqual([2])
  })

  it("leaves the miss mode after an answer", () => {
    expect(press(emptyUi(), night(), "KeyM", "KeyT").ui.miss).toBe(false)
  })

  it("leaves the miss mode on Esc", () => {
    expect(press(emptyUi(), night(), "KeyM", "Escape").ui.miss).toBe(false)
  })

  it("ignores Q with Enter in the leaving speech as moving on", () => {
    const state = session(stages.leaving)

    expect(press(emptyUi(), state, "Enter").action).toEqual({ type: "finish_leaving" })
  })

  it("finds nothing in a mistyped digit code", () => {
    expect([digitOf("Digit12"), digitOf("xDigit1"), digitOf("Numpad")]).toEqual([null, null, null])
  })

  it("takes the group of the last event, not the first", () => {
    expect(undoGroup([{ action_id: "a" }, { action_id: "b" }]).actionId).toBe("b")
  })

  it("offers no sanctions on the finished screen", () => {
    expect(handleKey(emptyUi(), { ...speech(), stage: "finished" }, key("KeyQ")).action).toBeUndefined()
  })
})

describe("the last details", () => {
  it("does not finish the game on any other key once a result is known", () => {
    expect(handleKey(emptyUi(), { ...speech(), pendingResult: "draw" }, key("KeyJ")).action).toBeUndefined()
  })

  it("finds the last group among several", () => {
    expect(undoGroup([{ action_id: "a" }, { action_id: "b" }, { action_id: "c" }]).actionId).toBe("c")
  })
})

describe("the player filter after the game", () => {
  const over = () => session([{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }, { type: "finish_game", result: "draw" }])

  it("a number picks the player", () => {
    expect(press(emptyUi(), over(), "Digit4").ui.filter).toBe(4)
  })

  it("0 picks seat 10", () => {
    expect(press(emptyUi(), over(), "Digit0").ui.filter).toBe(10)
  })

  it("Esc drops the filter", () => {
    expect(press(emptyUi(), over(), "Digit4", "Escape").ui.filter).toBeNull()
  })

  it("has no filter during the game", () => {
    expect(press(emptyUi(), speech(), "Digit4").ui.filter).toBeNull()
  })

  it("starts with no filter", () => {
    expect(emptyUi().filter).toBeNull()
  })
})

describe("the numpad Enter", () => {
  const base = [{ type: "finish_deal" }, { type: "assign_roles", seats: [1, 3, 4, 2] }]
  const toBest = [...base, { type: "start_vote" }, { type: "shoot", seats: [5] }, { type: "don_check" }, { type: "sheriff_check" }]
  const voting = () => session([...base, { type: "nominate", seats: [5] }, { type: "next_speaker" }, { type: "nominate", seats: [6] }, { type: "start_vote" }])
  const confirm = (ui, state, ...codes) => handleKey(press(ui, state, ...codes).ui, state, key("NumpadEnter"))

  it.each([["NumpadEnter", "Enter"], ["Enter", "Enter"], ["Numpad1", "Numpad1"], ["KeyA", "KeyA"]])("reads %s as %s", (code, expected) => {
    expect(keyCode(code)).toBe(expected)
  })

  it("assigns the roles", () => {
    expect(confirm(emptyUi(), session([base[0]]), "Digit1", "Digit2", "Digit3", "Digit4").action).toEqual({ type: "assign_roles", seats: [1, 2, 3, 4] })
  })

  it("finishes the deal", () => {
    expect(confirm(emptyUi(), replay(players, []), "KeyS").action).toEqual({ type: "finish_deal", mode: "static", seats: [], text: null })
  })

  it("saves the marked seats of a pending action", () => {
    expect(confirm(emptyUi(), speech(), "KeyS", "Numpad2", "Numpad0").action).toEqual({ type: "suspect", seats: [2, 10] })
  })

  it("applies a sanction to the speaker", () => {
    expect(confirm(emptyUi(), speech(), "KeyF").action).toEqual({ type: "foul", seats: [] })
  })

  it("casts the vote", () => {
    expect(confirm(emptyUi(), voting(), "Numpad1", "Numpad2").action).toEqual({ type: "vote_for", seats: [1, 2] })
  })

  it("skips a night check", () => {
    expect(confirm(emptyUi(), session([...base, { type: "start_vote" }, { type: "shoot", seats: [5] }])).action).toEqual({ type: "don_check", seats: [] })
  })

  it("skips the best move", () => {
    expect(confirm(emptyUi(), session(toBest)).action).toEqual({ type: "best_move", seats: [] })
  })

  it("saves the will", () => {
    const ui = { ...emptyUi(), will: { ...emptyUi().will, text: "план" } }

    expect(confirm(ui, session([...toBest, { type: "best_move" }])).action).toEqual({ type: "will", ...emptyUi().will, text: "план" })
  })

  it("lets the next player leave", () => {
    expect(confirm(emptyUi(), session([...toBest, { type: "best_move" }])).action).toEqual({ type: "finish_leaving" })
  })

  it.each([[{ shift: true }], [{ ctrl: true }], [{ repeat: true }]])("acts as Enter with %o", (extra) => {
    const ui = { ...emptyUi(), marks: [1] }

    expect(handleKey(ui, voting(), key("NumpadEnter", extra))).toEqual(handleKey(ui, voting(), key("Enter", extra)))
  })
})
