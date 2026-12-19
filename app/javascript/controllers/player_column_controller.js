import { Controller } from "@hotwired/stimulus"

// The judge reads the players off the table seat by seat, so Tab in a player field goes to the next seat's player
// rather than to the role beside it, and Shift+Tab to the previous seat's. Past the first and the last seat the
// browser moves the focus as usual. The other columns keep their natural order, with no tabindex to maintain.
export default class extends Controller {
  static targets = ["input"]

  tab(event) {
    if (event.key !== "Tab" || event.ctrlKey || event.altKey || event.metaKey) return

    const inputs = this.inputTargets
    const next = inputs[inputs.indexOf(event.currentTarget) + (event.shiftKey ? -1 : 1)]
    if (!next) return

    event.preventDefault()
    next.focus()
  }
}
