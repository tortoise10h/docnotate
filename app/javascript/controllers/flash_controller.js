import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["item"]

  connect() {
    this.boundBeforeCache = this.handleBeforeCache.bind(this)
    document.addEventListener("turbo:before-cache", this.boundBeforeCache)
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.boundBeforeCache)
  }

  dismiss(event) {
    const item = event.currentTarget.closest("[data-flash-target='item']")
    item?.remove()
    if (this.itemTargets.length === 0) {
      this.element.remove()
    }
  }

  handleBeforeCache() {
    this.element.remove()
  }
}
