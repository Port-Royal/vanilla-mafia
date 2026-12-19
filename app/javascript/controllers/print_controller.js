import { Controller } from "@hotwired/stimulus"

// Opens the browser's print dialog: the CSP lets no inline handler call window.print.
export default class extends Controller {
  print() {
    window.print()
  }
}
