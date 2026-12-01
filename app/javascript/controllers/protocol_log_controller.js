import { Controller } from "@hotwired/stimulus"
import { replay } from "live_protocol/machine"
import { renderReview, renderReviewBody } from "live_protocol/review_log"

// The live protocol of a finished game under the protocol form. Picking a player highlights their
// records; the picker stays in place so it keeps the focus.
export default class extends Controller {
  static values = { players: Array, events: Array, texts: Object }

  connect() {
    this.state = replay(this.playersValue, this.eventsValue)
    this.element.innerHTML = renderReview(this.state, this.textsValue)
    this.picker = this.element.querySelector("select")
    this.body = this.element.querySelector(".lp-review-body")
    this.onPick = this.pick.bind(this)
    this.picker.addEventListener("change", this.onPick)
  }

  disconnect() {
    this.picker.removeEventListener("change", this.onPick)
  }

  pick() {
    const seat = this.picker.value === "" ? null : Number(this.picker.value)
    this.body.innerHTML = renderReviewBody(this.state, this.textsValue, seat)
  }
}
