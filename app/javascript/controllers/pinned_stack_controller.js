import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["card"]
  static values = {
    activeIndex: { type: Number, default: 0 }
  }

  connect() {
    this.renderPositions()
  }

  activeIndexValueChanged() {
    this.renderPositions()
  }

  promote(event) {
    const card = event.currentTarget
    const cardIndex = Number(card.dataset.cardIndex)
    if (Number.isNaN(cardIndex) || cardIndex === this.activeIndexValue) return

    event.preventDefault()
    this.activeIndexValue = cardIndex
  }

  next(event) {
    event.preventDefault()
    event.stopPropagation()

    const count = this.cardTargets.length
    if (count <= 1) return

    this.activeIndexValue = (this.activeIndexValue + 1) % count
  }

  stop(event) {
    event.stopPropagation()
  }

  renderPositions() {
    const count = this.cardTargets.length
    if (count === 0) return

    const active = ((this.activeIndexValue % count) + count) % count

    this.cardTargets.forEach((card, idx) => {
      const offset = (idx - active + count) % count
      if (offset === 0) {
        card.dataset.stackPosition = "0"
        card.hidden = false
        card.setAttribute("aria-hidden", "false")
      } else if (offset <= 2) {
        card.dataset.stackPosition = String(offset)
        card.hidden = false
        card.setAttribute("aria-hidden", "true")
      } else {
        card.dataset.stackPosition = "hidden"
        card.hidden = true
        card.setAttribute("aria-hidden", "true")
      }
    })
  }
}
