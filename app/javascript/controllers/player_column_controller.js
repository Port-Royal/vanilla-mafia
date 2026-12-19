import { Controller } from "@hotwired/stimulus"

// The judge reads the players off the table seat by seat, so Tab in a player field goes to the next seat's player, and
// Shift+Tab to the previous seat's, when the browser would otherwise stop at fields of no use yet:
// - the rows have nothing else to fill (a game kept live shows the seats and the players only), or
// - the seat it goes to has no player yet (the names are being entered).
// Otherwise the browser moves the focus as usual, across the row's results. Past the first and the last seat it always
// does. The other columns keep their natural order, with no tabindex to maintain.
export default class extends Controller {
  static targets = ["input"]

  tab(event) {
    if (event.key !== "Tab" || event.ctrlKey || event.altKey || event.metaKey) return

    const inputs = this.inputTargets
    const current = event.currentTarget
    const target = inputs[inputs.indexOf(current) + (event.shiftKey ? -1 : 1)]
    if (!target) return
    // Tab would go on along this row; Shift+Tab back along the row above.
    const passedRow = event.shiftKey ? target : current
    if (this.hasOtherFields(passedRow) && target.value.trim() !== "") return

    event.preventDefault()
    target.focus()
  }

  // Whether the player's row has a field the browser would stop at besides the player.
  hasOtherFields(input) {
    return Array.from(input.closest("tr").querySelectorAll("input, select, textarea")).some((field) =>
      field !== input && field.type !== "hidden" && !field.disabled && !field.closest("[hidden]"))
  }
}
