import { Controller } from "@hotwired/stimulus"

// A game kept live gets its roles in the live protocol and its results after the game, so until a result is chosen
// the protocol table shows the seats and the players only. The result fields are disabled while hidden: a disabled
// field is not posted, so it cannot save a blank over a stored value, and it keeps what was typed in it.
export default class extends Controller {
  static targets = ["result", "finished"]
  static values = { live: { type: String, default: "in_progress" } }

  connect() {
    this.update()
  }

  update() {
    const chosen = this.resultTargets.find((radio) => radio.checked)
    const finished = Boolean(chosen) && chosen.value !== this.liveValue

    this.finishedTargets.forEach((element) => {
      element.hidden = !finished
      // A field without a name is read only, as the first killed marked by the live journal, and stays disabled.
      element.querySelectorAll("[name]").forEach((field) => {
        field.disabled = !finished
      })
    })
  }
}
