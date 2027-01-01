import { Controller } from "@hotwired/stimulus"

// Plays the route-level change after a Turbo Stream replaces the overview.
// A changed route's bar starts at its previous length and eases to the new
// one, and that route's pending count ticks with it. A recorded pickup also
// leaves a marker on the route.
const HIGHLIGHT_CLASSES = [ "ring-2", "ring-sage", "dark:ring-sage-dark" ]
const HIGHLIGHT_DURATION = 1600
const COUNT_DELAY = 280

export default class extends Controller {
  connect() {
    this.timeouts = []
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches

    this.element
      .querySelectorAll("[data-pending-overview-track][data-pending-overview-updated='true']")
      .forEach((track) => {
        const row = track.closest("[data-pending-overview-row]")
        this.animateCount(row?.querySelector("[data-pending-overview-count]"), reduced)
        this.animateCount(row?.querySelector("[data-pending-overview-missing-count]"), reduced)
        this.animateTrack(track, reduced)
        if (track.dataset.pickupJustNow === "true" || track.dataset.missingJustNow === "true" || !row) return

        row.classList.add(...HIGHLIGHT_CLASSES)
        this.timeouts.push(setTimeout(() => row.classList.remove(...HIGHLIGHT_CLASSES), HIGHLIGHT_DURATION))
      })

    this.animateCount(this.element.querySelector("[data-pending-overview-total]"), reduced)
    this.announce()
  }

  disconnect() {
    this.timeouts?.forEach((timeout) => clearTimeout(timeout))
    this.timeouts = []
  }

  animateTrack(track, reduced) {
    const from = track.dataset.previousPercent
    const to = track.dataset.pendingPercent
    if (reduced || from == null || to == null || from === to) return

    const fill = track.querySelector("[data-pending-overview-fill]")
    const notch = track.querySelector("[data-pending-overview-notch]")
    this.rewind(fill, "width", `${from}%`)
    this.rewind(notch, "left", `${from}%`)
    track.getBoundingClientRect()
    this.play(fill, "width", `${to}%`)
    this.play(notch, "left", `${to}%`)
  }

  rewind(element, property, value) {
    if (!element) return

    element.style.transition = "none"
    element.style[property] = value
  }

  play(element, property, value) {
    if (!element) return

    element.style.transition = ""
    element.style[property] = value
  }

  animateCount(element, reduced) {
    if (!element || reduced) return

    const previous = Number(element.dataset.previousCount)
    const current = Number(element.dataset.pendingCount)
    if (!Number.isFinite(previous) || !Number.isFinite(current) || previous === current) return

    element.textContent = String(previous)
    this.timeouts.push(setTimeout(() => {
      element.textContent = String(current)
      element.classList.add("pickup-count-pop")
    }, COUNT_DELAY))
  }

  announce() {
    const live = document.getElementById("pending-overview-announcer")
    if (!live) return

    const missing = [ ...this.element.querySelectorAll("[data-missing-just-now='true']") ]
    const pickups = [ ...this.element.querySelectorAll("[data-pickup-just-now='true']") ]
    if (missing.length === 0 && pickups.length === 0) {
      live.textContent = ""
      return
    }

    const total = this.element.querySelector("[data-pending-overview-total]")?.dataset.pendingCount
    const sentences = missing.map((track) => {
      const name = track.dataset.routeLabel || "A route"
      return `Missing pickup on ${name}. ${track.dataset.missingCount} missing on this route.`
    })
    pickups.forEach((track) => {
      const name = track.dataset.routeLabel || "A route"
      sentences.push(`Pickup on ${name}. ${track.dataset.pendingCount} pending on this route.`)
    })
    if (total != null) sentences.push(`${total} pending overall.`)
    live.textContent = sentences.join(" ")
  }
}
