import { Controller } from "@hotwired/stimulus"

// Boxes of which one at most is marked, as the first killed of a game: marking one takes the mark off the others.
// They are unmarked without a change event, since the server moves the mark itself when it saves the marked box.
export default class extends Controller {
  static targets = ["choice"]

  pick(event) {
    if (!event.target.checked) return

    this.choiceTargets.forEach((choice) => {
      if (choice !== event.target) choice.checked = false
    })
  }
}
