import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"
import { catchUp } from "overlay/catch_up"

// The overlay of one table: reloads onto the table's current game whenever the server announces
// a different one, and after a lost connection, since an announcement may have been missed.
// data-subscribed marks a live subscription: an announcement made before it is set is not heard, so the page then asks
// which game is current.
export default class extends Controller {
  static values = { table: Number, gameId: String }

  connect() {
    this.connectedOnce = false
    this.subscription = createConsumer().subscriptions.create(
      { channel: "TableOverlayChannel", table: this.tableValue },
      {
        connected: () => this.connected(),
        disconnected: () => this.unmarkSubscribed(),
        received: (data) => this.received(data)
      }
    )
  }

  disconnect() {
    this.subscription.unsubscribe()
    this.unmarkSubscribed()
  }

  connected() {
    if (this.connectedOnce) this.reload()
    else this.subscription.perform("report_current")
    this.connectedOnce = true
    this.element.dataset.subscribed = "true"
  }

  unmarkSubscribed() {
    delete this.element.dataset.subscribed
  }

  received(data) {
    const current = data.game_id === null ? "" : String(data.game_id)
    if (data.answer) catchUp({ key: `table:${this.tableValue}`, drawn: this.gameIdValue, current, reload: () => this.reload() })
    else if (current !== this.gameIdValue) this.reload()
  }

  reload() {
    window.location.reload()
  }
}
