import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { label: { type: String, default: "Version saved" } }

  submitted(event) {
    if (event.detail?.success) {
      this.element.dispatchEvent(new CustomEvent("topbar-feedback:show", {
        bubbles: true,
        detail: { icon: "check", label: this.labelValue }
      }))
    } else {
      this.element.dispatchEvent(new CustomEvent("topbar-feedback:show", {
        bubbles: true,
        detail: { icon: "error", label: "Failed to save version" }
      }))
    }
  }
}
