import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["toggle", "panel", "backdrop", "frame"]

  connect() {
    this.boundKeydown = this.keydown.bind(this)
    document.addEventListener("keydown", this.boundKeydown)
    this.loaded = false
  }

  disconnect() {
    document.removeEventListener("keydown", this.boundKeydown)
  }

  toggle() {
    if (this.panelTarget.hidden) {
      this.open()
    } else {
      this.close()
    }
  }

  open() {
    this.panelTarget.hidden = false
    if (this.hasBackdropTarget) {
      this.backdropTarget.hidden = false
    }
    if (this.hasToggleTarget) {
      this.toggleTarget.setAttribute("aria-expanded", "true")
    }

    if (!this.loaded && this.hasFrameTarget) {
      const src = this.frameTarget.dataset.src || this.frameTarget.getAttribute("src")
      if (src && !this.frameTarget.getAttribute("src")) {
        this.frameTarget.src = src
      }
      this.loaded = true
    }
  }

  close() {
    if (this.panelTarget.hidden) return

    this.panelTarget.hidden = true
    if (this.hasBackdropTarget) {
      this.backdropTarget.hidden = true
    }
    if (this.hasToggleTarget) {
      this.toggleTarget.setAttribute("aria-expanded", "false")
      this.toggleTarget.focus()
    }
  }

  keydown(event) {
    if (this.panelTarget.hidden) return

    if (event.key === "Escape") {
      event.preventDefault()
      this.close()
    } else if (this.isDirNavShortcut(event)) {
      event.preventDefault()
      event.stopImmediatePropagation()
      this.focusDirNavInput()
    }
  }

  isDirNavShortcut(event) {
    const isMac = /Mac|iPod|iPhone|iPad/i.test(navigator.platform)
    const primaryMod = isMac ? event.metaKey && !event.ctrlKey : event.ctrlKey && !event.metaKey
    return primaryMod && !event.altKey && !event.shiftKey && event.key === "/"
  }

  focusDirNavInput() {
    const input = this.panelTarget.querySelector("[data-dir-nav-target='input']")
    if (input) {
      input.focus()
    } else if (this.hasFrameTarget) {
      this.frameTarget.dataset.dirNavRefocus = "true"
    }
  }
}
