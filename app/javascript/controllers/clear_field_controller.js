import { Controller } from "@hotwired/stimulus"

// Clears a date/time input so submitting the form stores nil instead of
// restoring the value that was saved when the form loaded.
export default class extends Controller {
  static targets = ["input"]

  clear(event) {
    event.preventDefault()
    this.inputTarget.value = ""
    this.inputTarget.focus()
  }
}
