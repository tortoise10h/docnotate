import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    static targets = ["pageInput", "pageTotal", "zoomLabel", "fitSelect"]

    connect() {
        this.boundState = event => this.applyState(event.detail || {})
        this.boundPage = event => this.applyPage(event.detail?.page)
        document.addEventListener("pdf-viewer:state", this.boundState)
        document.addEventListener("pdf-viewer:pageChange", this.boundPage)
        document.dispatchEvent(new CustomEvent("pdf-viewer:toolbar-ready"))
    }

    disconnect() {
        document.removeEventListener("pdf-viewer:state", this.boundState)
        document.removeEventListener("pdf-viewer:pageChange", this.boundPage)
    }

    applyState(state) {
        if (Number.isFinite(state.total)) {
            this.pageTotalTarget.textContent = String(state.total)
            this.pageInputTarget.max = String(state.total)
        }
        if (Number.isFinite(state.zoom)) {
            this.zoomLabelTarget.textContent = `${Math.round(state.zoom * 100)}%`
        }
        if (state.zoomMode) this.updateFitMode(state.zoomMode)
        if (Number.isFinite(state.page)) this.applyPage(state.page)
    }

    updateFitMode(mode) {
        if (!this.hasFitSelectTarget) return
        this.fitSelectTarget.value = ["fit-width", "fit-page"].includes(mode) ? mode : "custom"
    }

    selectFitMode(event) {
        if (event.currentTarget.value === "fit-width") this.fitWidth()
        if (event.currentTarget.value === "fit-page") this.fitPage()
    }

    applyPage(page) {
        if (!Number.isFinite(page)) return
        if (document.activeElement !== this.pageInputTarget) {
            this.pageInputTarget.value = String(page)
        }
    }

    jumpToPage(event) {
        const page = parseInt(event.currentTarget.value, 10)
        if (!Number.isFinite(page)) return
        document.dispatchEvent(new CustomEvent("pdf-viewer:jump-to-page", { detail: { page } }))
        event.currentTarget.blur()
    }

    zoomIn() {
        document.dispatchEvent(new CustomEvent("pdf-viewer:zoom-in"))
    }

    zoomOut() {
        document.dispatchEvent(new CustomEvent("pdf-viewer:zoom-out"))
    }

    fitWidth() {
        document.dispatchEvent(new CustomEvent("pdf-viewer:fit-width"))
    }

    fitPage() {
        document.dispatchEvent(new CustomEvent("pdf-viewer:fit-page"))
    }
}
