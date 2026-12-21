import { Controller } from "@hotwired/stimulus"
import { createConsumer } from "@rails/actioncable"

// The overlay of one table: reloads onto the table's current game whenever the server announces
// a different one, and after a lost connection, since an announcement may have been missed.
// data-subscribed marks a live subscription: an announcement made before it is set is not heard.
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
    this.connectedOnce = true
    this.element.dataset.subscribed = "true"
  }

  unmarkSubscribed() {
    delete this.element.dataset.subscribed
  }

  received(data) {
    const current = data.game_id === null ? "" : String(data.game_id)
    if (current !== this.gameIdValue) this.reload()
  }

  reload() {
    window.location.reload()
  }
}
