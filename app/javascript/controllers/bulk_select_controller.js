import { Controller } from "@hotwired/stimulus"

// Bulk row selection: a "select all" toggle plus per-row checkboxes.
export default class extends Controller {
  static targets = [ "checkbox", "toggleAll" ]

  connect() {
    this.syncToggleAll()
  }

  toggleAll(event) {
    const checked = event.target.checked
    this.checkboxTargets.forEach((checkbox) => { checkbox.checked = checked })
    this.syncToggleAll()
  }

  update() {
    this.syncToggleAll()
  }

  syncToggleAll() {
    if (!this.hasToggleAllTarget) return

    const total = this.checkboxTargets.length
    const checked = this.checkboxTargets.filter((checkbox) => checkbox.checked).length
    this.toggleAllTarget.checked = total > 0 && checked === total
    this.toggleAllTarget.indeterminate = checked > 0 && checked < total
  }
}
