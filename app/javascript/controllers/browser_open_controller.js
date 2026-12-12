import { Controller } from "@hotwired/stimulus"
import { openBrowserFile } from "utils/browser_file_open"

export default class extends Controller {
  static targets = ["input", "status"]

  connect() {
    this.dragDepth = 0
    this.boundDragEnter = this.handleDragEnter.bind(this)
    this.boundDragLeave = this.handleDragLeave.bind(this)
    this.boundDragOver = this.handleDragOver.bind(this)
    this.boundDrop = this.handleDrop.bind(this)
    this.element.addEventListener("dragenter", this.boundDragEnter)
    this.element.addEventListener("dragleave", this.boundDragLeave)
    this.element.addEventListener("dragover", this.boundDragOver)
    this.element.addEventListener("drop", this.boundDrop)
    this.clearStatus()
  }

  disconnect() {
    this.element.removeEventListener("dragenter", this.boundDragEnter)
    this.element.removeEventListener("dragleave", this.boundDragLeave)
    this.element.removeEventListener("dragover", this.boundDragOver)
    this.element.removeEventListener("drop", this.boundDrop)
  }

  chooseFile() {
    if (this.hasInputTarget) this.inputTarget.click()
  }

  async fileChosen(event) {
    const file = event.target.files?.[0]
    event.target.value = ""
    await this.openFile(file)
  }

  async openFile(file) {
    if (!file) return

    this.showStatus(`Opening ${file.name}…`)
    try {
      await openBrowserFile(file)
    } catch (error) {
      this.showStatus(error.message || "Unable to open file")
    }
  }

  handleDragEnter(event) {
    if (!event.dataTransfer?.types?.includes("Files")) return
    this.dragDepth += 1
    this.element.classList.add("home--drag-over")
  }

  handleDragLeave() {
    this.dragDepth = Math.max(0, this.dragDepth - 1)
    if (this.dragDepth === 0) this.element.classList.remove("home--drag-over")
  }

  handleDragOver(event) {
    if (event.dataTransfer?.types?.includes("Files")) event.preventDefault()
  }

  async handleDrop(event) {
    if (!event.dataTransfer?.types?.includes("Files")) return
    event.preventDefault()
    this.dragDepth = 0
    this.element.classList.remove("home--drag-over")
    await this.openFile(event.dataTransfer.files?.[0])
  }

  showStatus(message) {
    if (!this.hasStatusTarget) return
    this.statusTarget.textContent = message
    this.statusTarget.hidden = !message
  }

  clearStatus() {
    if (this.hasStatusTarget) this.showStatus("")
  }
}
