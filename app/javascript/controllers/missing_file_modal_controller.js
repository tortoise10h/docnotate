import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog"]

  connect() {
    this.boundBeforeCache = this.handleBeforeCache.bind(this)
    document.addEventListener("turbo:before-cache", this.boundBeforeCache)

    // Skip opening during Turbo preview renders so the dialog only prompts on the live visit.
    if (!document.documentElement.hasAttribute("data-turbo-preview")) {
      this.open()
    }
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.boundBeforeCache)
  }

  open() {
    if (this.hasDialogTarget && !this.dialogTarget.open) {
      this.dialogTarget.showModal()
    }
  }

  close() {
    if (this.hasDialogTarget && this.dialogTarget.open) {
      this.dialogTarget.close()
    }
  }

  backdropClick(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  handleBeforeCache() {
    this.close()
  }
}
