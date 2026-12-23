import { Controller } from "@hotwired/stimulus"

// Submits the surrounding form as soon as a field changes, so editor panels save inline.
// data-autosave-form-connected marks a form that saves: a change made before it is set is not submitted.
export default class extends Controller {
  static values = { delay: { type: Number, default: 600 } }

  connect() {
    this.element.dataset.autosaveFormConnected = "true"
  }

  disconnect() {
    clearTimeout(this.timer)
    delete this.element.dataset.autosaveFormConnected
  }

  submit() {
    clearTimeout(this.timer)
    this.element.requestSubmit()
  }

  submitLater() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => this.element.requestSubmit(), this.delayValue)
  }
}
