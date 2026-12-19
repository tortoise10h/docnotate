import { Controller } from "@hotwired/stimulus"

const SVG_NAMESPACE = "http://www.w3.org/2000/svg"

export default class extends Controller {
    static targets = ["dialog", "image", "caption", "original"]

    connect() {
        this.lastTrigger = null
        this.boundHandleError = this.handleError.bind(this)
        this.element.addEventListener("error", this.boundHandleError, true)
    }

    disconnect() {
        this.element.removeEventListener("error", this.boundHandleError, true)
    }

    open(event) {
        const trigger = event.target.closest("[data-document-image-trigger]")
        if (!trigger || !this.element.contains(trigger)) return
        if (!this.hasDialogTarget || !this.hasImageTarget) return

        const img = trigger.querySelector("img")
        if (!img) return

        event.preventDefault()
        this.lastTrigger = trigger

        const wrapper = trigger.closest("[data-document-image]")
        const caption = wrapper?.querySelector(".document-image__caption")?.textContent?.trim() || ""
        const src = img.currentSrc || img.src

        this.imageTarget.src = src
        this.imageTarget.alt = img.alt || ""
        this.captionTarget.textContent = caption
        this.captionTarget.hidden = !caption
        this.originalTarget.href = src
        this.dialogTarget.showModal()
    }

    close() {
        if (this.hasDialogTarget && this.dialogTarget.open) this.dialogTarget.close()
    }

    backdropClick(event) {
        if (event.target === this.dialogTarget) this.close()
    }

    closed() {
        if (this.hasImageTarget) this.imageTarget.removeAttribute("src")
        if (this.lastTrigger?.isConnected) this.lastTrigger.focus()
        this.lastTrigger = null
    }

    handleError(event) {
        const img = event.target
        if (!(img instanceof HTMLImageElement)) return
        if (this.hasImageTarget && img === this.imageTarget) return

        this.replaceWithPlaceholder(img)
    }

    replaceWithPlaceholder(img) {
        const wrapper = img.closest("[data-document-image]")
        if (!wrapper || wrapper.dataset.documentImageFailed === "true") return

        wrapper.dataset.documentImageFailed = "true"
        wrapper.classList.add("document-image--failed")

        const trigger = img.closest("[data-document-image-trigger]")
        const label = img.dataset.documentImageLabel || img.alt || "Image"
        const placeholder = this.buildPlaceholder(label)

        if (trigger) trigger.replaceWith(placeholder)
        else img.replaceWith(placeholder)

        if (this.lastTrigger && !this.lastTrigger.isConnected) this.lastTrigger = null
    }

    buildPlaceholder(label) {
        const placeholder = document.createElement("span")
        placeholder.className = "document-image__placeholder"
        placeholder.setAttribute("role", "img")
        placeholder.setAttribute("aria-label", `Image cannot be shown: ${label}`)

        const icon = document.createElementNS(SVG_NAMESPACE, "svg")
        icon.setAttribute("class", "document-image__placeholder-icon")
        icon.setAttribute("width", "22")
        icon.setAttribute("height", "22")
        icon.setAttribute("viewBox", "0 0 24 24")
        icon.setAttribute("fill", "none")
        icon.setAttribute("stroke", "currentColor")
        icon.setAttribute("stroke-width", "1.8")
        icon.setAttribute("stroke-linecap", "round")
        icon.setAttribute("stroke-linejoin", "round")
        icon.setAttribute("aria-hidden", "true")

        const frame = document.createElementNS(SVG_NAMESPACE, "rect")
        frame.setAttribute("width", "18")
        frame.setAttribute("height", "18")
        frame.setAttribute("x", "3")
        frame.setAttribute("y", "3")
        frame.setAttribute("rx", "2")

        const dot = document.createElementNS(SVG_NAMESPACE, "circle")
        dot.setAttribute("cx", "9")
        dot.setAttribute("cy", "9")
        dot.setAttribute("r", "2")

        const mountain = document.createElementNS(SVG_NAMESPACE, "path")
        mountain.setAttribute("d", "m21 15-3.086-3.086a2 2 0 0 0-2.828 0L6 21")

        icon.append(frame, dot, mountain)

        const message = document.createElement("span")
        message.className = "document-image__placeholder-message"
        message.textContent = "Image cannot be shown"

        const labelNode = document.createElement("span")
        labelNode.className = "document-image__placeholder-label"
        labelNode.textContent = label

        placeholder.append(icon, message, labelNode)
        return placeholder
    }
}
