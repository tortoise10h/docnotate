import { Controller } from "@hotwired/stimulus"
import {
    PDF_HIGHLIGHT_COLORS,
    anchorRects,
    collapseWhitespace,
    commentPageNumber,
    compactText,
    computePageOffsets,
    extractContext,
    findCommentAtPoint,
    highlightColorFor,
    locateQuoteInPage,
    normalizeRects,
    pageNumberOf,
    parseAnchorData,
    readingOrder
} from "utils/pdf_anchors"

const MAX_RENDERED_PAGES = 12
const MIN_ZOOM = 0.4
const MAX_ZOOM = 3
const ZOOM_FACTOR = 1.1
const PAGE_OBSERVER_MARGIN = "700px 0px"
const PAGE_TOP_OFFSET = 116
const DEFAULT_COLOR = "green"

export default class extends Controller {
    static targets = ["status", "pages", "scroller", "notes", "pageInput", "pageTotal", "zoomLabel"]
    static values = {
        url: String,
        workerSrc: String,
        cMapUrl: String,
        standardFontDataUrl: String,
        wasmUrl: String,
        iccUrl: String,
        metadataUrl: String,
        documentId: Number,
        readonly: Boolean
    }

    connect() {
        this.abortController = new AbortController()
        this.aborted = false
        this.pdfjsLib = null
        this.pdfDocument = null
        this.loadingTask = null
        this.pageElements = new Map()
        this.pageSizes = new Map()
        this.pageViews = new Map()
        this.pageTokens = new Map()
        this.pageTextCache = new Map()
        this.renderedStack = []
        this.visiblePages = new Set()
        this.comments = []
        this.anchorData = new Map()
        this.resolutionState = new Map()
        this.activeId = null
        this.focusedCommentId = null
        this.pendingSelection = null
        this.pendingSelectionColor = DEFAULT_COLOR
        this.zoomMode = "fit-width"
        this.zoom = 1
        this.currentPage = 1
        this.basePageSize = null
        this.numPages = 0
        this.scrollTick = false
        this.resizeTimer = null
        this.marginFrame = null

        this.loadCommentsFromPayload()
        this.bindEvents()
        this.showStatus("loading", "Loading PDF…")
        this.openDocument()
    }

    disconnect() {
        this.aborted = true
        this.abortController?.abort()
        clearTimeout(this.resizeTimer)
        if (this.marginFrame) cancelAnimationFrame(this.marginFrame)
        this.observer?.disconnect()
        this.pageViews.forEach(view => {
            try { view.renderTask?.cancel() } catch {}
            try { view.textLayer?.cancel() } catch {}
        })
        try { this.pdfDocument?.destroy() } catch {}
        try { this.loadingTask?.destroy() } catch {}
        this.pdfDocument = null
        this.loadingTask = null
    }

    bindEvents() {
        const { signal } = this.abortController
        const pages = this.pagesTarget

        pages.addEventListener("mousedown", event => this.handleMouseDown(event), { signal })
        pages.addEventListener("mouseup", event => this.handleMouseUp(event), { signal })
        pages.addEventListener("click", event => this.handleClick(event), { signal })
        pages.addEventListener("mousemove", event => this.handleMouseMove(event), { signal })

        window.addEventListener("scroll", () => this.onScroll(), { passive: true, signal })
        window.addEventListener("resize", () => this.onResize(), { signal })
        document.addEventListener("keydown", event => this.handleKeydown(event), { signal })
    }

    csrfToken() {
        return document.querySelector('meta[name="csrf-token"]')?.content
    }

    // ---------- loading ----------
    async openDocument() {
        try {
            const pdfjsLib = await import("pdfjs-dist")
            if (this.aborted) return

            this.pdfjsLib = pdfjsLib
            pdfjsLib.GlobalWorkerOptions.workerSrc = this.workerSrcValue

            const loadingTask = pdfjsLib.getDocument({
                url: this.urlValue,
                cMapUrl: this.cMapUrlValue,
                cMapPacked: true,
                standardFontDataUrl: this.standardFontDataUrlValue,
                wasmUrl: this.wasmUrlValue,
                iccUrl: this.iccUrlValue,
                enableScripting: false,
                enableXfa: false,
                isEvalSupported: false
            })
            this.loadingTask = loadingTask
            loadingTask.onPassword = (updatePassword, reason) => {
                const incorrect = reason === pdfjsLib.PasswordResponses?.INCORRECT_PASSWORD
                this.promptPassword(updatePassword, incorrect)
            }

            const pdfDocument = await loadingTask.promise
            if (this.aborted) {
                pdfDocument.destroy()
                return
            }

            this.pdfDocument = pdfDocument
            this.numPages = pdfDocument.numPages

            const firstPage = await pdfDocument.getPage(1)
            if (this.aborted) return
            const baseViewport = firstPage.getViewport({ scale: 1 })
            this.basePageSize = { width: baseViewport.width, height: baseViewport.height }
            this.pageSizes.set(1, { ...this.basePageSize })

            this.pageTotalTarget.textContent = String(this.numPages)
            this.pageInputTarget.max = String(this.numPages)
            this.zoom = this.scaleForMode()
            this.updateZoomLabel()
            this.buildPageElements()
            this.showStatus(null)
            this.observePages()
            this.renderNearbyPages()
            this.updatePageCounter()
            this.persistPageCount()
            this.loadOutline()
            this.resolvePendingAnchors()
            this.dispatchMarksApplied()
        } catch (error) {
            if (this.aborted) return
            this.showError(error)
        }
    }

    showStatus(kind, message) {
        const status = this.statusTarget
        if (!kind) {
            status.hidden = true
            status.replaceChildren()
            return
        }
        const box = document.createElement("div")
        box.className = `pdf-viewer__message pdf-viewer__message--${kind}`
        box.setAttribute("role", kind === "error" ? "alert" : "status")
        box.textContent = message
        status.replaceChildren(box)
        status.hidden = false
    }

    showError(error) {
        const name = error?.name || ""
        let message = "Unable to open this PDF."
        if (name === "PasswordException") {
            message = "This PDF is protected by a password."
        } else if (name === "InvalidPDFException") {
            message = "This file is not a valid PDF."
        } else if (name === "MissingPDFException" || name === "UnexpectedResponseException") {
            message = "This PDF could not be loaded. The file may be missing on disk."
        }
        console.error("PDF load failed", error)
        this.showStatus("error", message)
    }

    promptPassword(updatePassword, incorrect) {
        const status = this.statusTarget
        status.hidden = false
        status.replaceChildren()

        const form = document.createElement("form")
        form.className = "pdf-viewer__password-form"

        const label = document.createElement("label")
        label.className = "pdf-viewer__password-label"
        label.textContent = incorrect ? "Incorrect password. Enter it again." : "This PDF is password protected. Enter the password to open it."
        label.htmlFor = "pdf_password_input"

        const row = document.createElement("div")
        row.className = "pdf-viewer__password-row"

        const input = document.createElement("input")
        input.type = "password"
        input.id = "pdf_password_input"
        input.className = "input pdf-viewer__password-input"
        input.autocomplete = "off"
        input.required = true

        const button = document.createElement("button")
        button.type = "submit"
        button.className = "button pdf-viewer__password-submit"
        button.textContent = "Open PDF"

        row.append(input, button)
        form.append(label, row)
        form.addEventListener("submit", event => {
            event.preventDefault()
            if (!input.value) return
            this.showStatus("loading", "Unlocking PDF…")
            updatePassword(input.value)
        })
        status.append(form)
        input.focus()
    }

    persistPageCount() {
        if (this.readonlyValue || !this.metadataUrlValue || !this.numPages) return
        const token = this.csrfToken()
        fetch(this.metadataUrlValue, {
            method: "PATCH",
            headers: {
                "Content-Type": "application/json",
                "Accept": "application/json",
                ...(token ? { "X-CSRF-Token": token } : {})
            },
            body: JSON.stringify({ page_count: this.numPages })
        }).catch(() => {})
    }

    // ---------- layout & zoom ----------
    scaleForMode() {
        if (!this.basePageSize) return 1
        const width = Math.max(240, this.scrollerTarget.clientWidth - 48)
        const widthScale = width / this.basePageSize.width

        if (this.zoomMode === "fit-page") {
            const height = Math.max(320, window.innerHeight - 230)
            const heightScale = height / this.basePageSize.height
            return Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, Math.min(widthScale, heightScale)))
        }
        if (this.zoomMode === "fit-width") {
            return Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, widthScale))
        }
        return Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, this.zoom))
    }

    buildPageElements() {
        this.pagesTarget.replaceChildren()
        this.pageElements.clear()
        this.pageViews.clear()
        this.renderedStack = []
        this.visiblePages.clear()

        for (let num = 1; num <= this.numPages; num++) {
            const pageEl = document.createElement("div")
            pageEl.className = "pdf-viewer__page"
            pageEl.dataset.pageNumber = String(num)

            const highlightLayer = document.createElement("div")
            highlightLayer.className = "pdf-viewer__highlight-layer"

            const textLayer = document.createElement("div")
            textLayer.className = "pdf-viewer__text-layer textLayer"

            pageEl.append(highlightLayer, textLayer)
            this.applyPageGeometry(pageEl, num)
            this.pagesTarget.append(pageEl)
            this.pageElements.set(num, pageEl)
        }
    }

    applyPageGeometry(pageEl, num) {
        const size = this.pageSizes.get(num) || this.basePageSize
        if (!size) return
        pageEl.style.width = `${size.width * this.zoom}px`
        pageEl.style.height = `${size.height * this.zoom}px`
        pageEl.style.setProperty("--total-scale-factor", String(this.zoom))
        pageEl.style.setProperty("--scale-factor", String(this.zoom))
        pageEl.style.setProperty("--scale-round-x", "1px")
        pageEl.style.setProperty("--scale-round-y", "1px")
    }

    updateZoomLabel() {
        if (!this.hasZoomLabelTarget) return
        this.zoomLabelTarget.textContent = `${Math.round(this.zoom * 100)}%`
    }

    captureScrollAnchor() {
        if (!this.pageElements.size) return null
        const anchorY = PAGE_TOP_OFFSET
        let chosen = null
        for (const [num, pageEl] of this.pageElements) {
            const rect = pageEl.getBoundingClientRect()
            if (rect.bottom >= anchorY && rect.top <= anchorY) {
                chosen = { num, pageEl, rect }
                break
            }
        }
        if (!chosen) {
            const first = this.pageElements.get(1)
            return first ? { num: 1, fraction: 0 } : null
        }
        const fraction = Math.max(0, Math.min(1, (anchorY - chosen.rect.top) / Math.max(1, chosen.rect.height)))
        return { num: chosen.num, fraction }
    }

    restoreScrollAnchor(anchor) {
        if (!anchor) return
        const pageEl = this.pageElements.get(anchor.num)
        if (!pageEl) return
        const rect = pageEl.getBoundingClientRect()
        const targetY = rect.top + rect.height * anchor.fraction
        window.scrollTo({ top: Math.max(0, window.scrollY + targetY - PAGE_TOP_OFFSET) })
    }

    applyZoomChange(mutator) {
        const anchor = this.captureScrollAnchor()
        this.zoomMode = "custom"
        const next = mutator(this.zoom)
        this.zoom = Math.max(MIN_ZOOM, Math.min(MAX_ZOOM, Number(next.toFixed(3))))
        this.rerenderAtNewZoom(anchor)
    }

    setZoomMode(mode) {
        const anchor = this.captureScrollAnchor()
        this.zoomMode = mode
        this.zoom = this.scaleForMode()
        this.rerenderAtNewZoom(anchor)
    }

    rerenderAtNewZoom(anchor) {
        this.pageViews.forEach((view, num) => {
            try { view.renderTask?.cancel() } catch {}
            try { view.textLayer?.cancel() } catch {}
            this.pageTokens.set(num, (this.pageTokens.get(num) || 0) + 1)
            view.rendered = false
            view.rendering = false
            view.renderPromise = null
            view.scale = null
            view.canvas?.remove()
            const pageEl = this.pageElements.get(num)
            const textLayer = pageEl?.querySelector(".pdf-viewer__text-layer")
            if (textLayer) textLayer.replaceChildren()
        })
        this.renderedStack = []
        this.visiblePages.clear()
        for (const [num, pageEl] of this.pageElements) {
            this.applyPageGeometry(pageEl, num)
        }
        this.restoreScrollAnchor(anchor)
        this.updateZoomLabel()
        this.renderNearbyPages()
        this.updatePageCounter()
        this.renderMarginNotes()
    }

    zoomIn() {
        this.applyZoomChange(current => current * ZOOM_FACTOR)
    }

    zoomOut() {
        this.applyZoomChange(current => current / ZOOM_FACTOR)
    }

    fitWidth() {
        this.setZoomMode("fit-width")
    }

    fitPage() {
        this.setZoomMode("fit-page")
    }

    jumpToPage(event) {
        const page = parseInt(event.currentTarget.value, 10)
        if (!Number.isFinite(page)) return
        this.scrollToPageNumber(page)
        event.currentTarget.blur()
    }

    scrollToPage(event) {
        const page = event?.detail?.page ?? event
        if (!Number.isFinite(Number(page))) return
        this.scrollToPageNumber(Number(page), { behavior: "smooth" })
    }

    scrollToPageNumber(page, { behavior = "smooth" } = {}) {
        const clamped = Math.max(1, Math.min(this.numPages || 1, page))
        const pageEl = this.pageElements.get(clamped)
        if (!pageEl) return
        const rect = pageEl.getBoundingClientRect()
        window.scrollTo({ top: Math.max(0, window.scrollY + rect.top - PAGE_TOP_OFFSET + 12), behavior })
        this.pageInputTarget.value = String(clamped)
        this.currentPage = clamped
    }

    // ---------- page virtualization & rendering ----------
    observePages() {
        this.observer?.disconnect()
        this.observer = new IntersectionObserver(entries => {
            for (const entry of entries) {
                const num = Number(entry.target.dataset.pageNumber)
                if (!Number.isFinite(num)) continue
                if (entry.isIntersecting) {
                    this.visiblePages.add(num)
                    this.renderPage(num)
                } else {
                    this.visiblePages.delete(num)
                }
            }
        }, { root: null, rootMargin: PAGE_OBSERVER_MARGIN, threshold: 0 })

        this.pageElements.forEach(pageEl => this.observer.observe(pageEl))
    }

    nearbyPageNumbers() {
        const numbers = []
        const margin = 700
        for (const [num, pageEl] of this.pageElements) {
            const rect = pageEl.getBoundingClientRect()
            if (rect.bottom >= -margin && rect.top <= window.innerHeight + margin) {
                numbers.push(num)
            }
        }
        return numbers
    }

    renderNearbyPages() {
        this.nearbyPageNumbers().forEach(num => {
            this.visiblePages.add(num)
            this.renderPage(num)
        })
    }

    renderPage(num) {
        if (!this.pdfDocument || this.aborted) return Promise.resolve()
        const pageEl = this.pageElements.get(num)
        if (!pageEl) return Promise.resolve()

        let view = this.pageViews.get(num)
        if (view?.rendered && view.scale === this.zoom) {
            this.renderPageHighlights(num)
            return Promise.resolve()
        }
        if (view?.rendering && view.scale === this.zoom && view.renderPromise) {
            return view.renderPromise
        }

        const token = (this.pageTokens.get(num) || 0) + 1
        this.pageTokens.set(num, token)
        if (view?.renderTask) {
            try { view.renderTask.cancel() } catch {}
        }
        if (view?.textLayer) {
            try { view.textLayer.cancel() } catch {}
        }

        view = this.ensurePageView(num)
        view.rendered = false
        view.rendering = true
        view.scale = this.zoom

        const renderPromise = (async () => {
            try {
                const page = await this.pdfDocument.getPage(num)
                if (this.aborted || token !== this.pageTokens.get(num)) return
                const viewport = page.getViewport({ scale: this.zoom })

                this.pageSizes.set(num, { width: viewport.width / this.zoom, height: viewport.height / this.zoom })
                pageEl.style.width = `${viewport.width}px`
                pageEl.style.height = `${viewport.height}px`

                const outputScale = window.devicePixelRatio || 1
                const canvas = document.createElement("canvas")
                canvas.className = "pdf-viewer__canvas"
                canvas.width = Math.floor(viewport.width * outputScale)
                canvas.height = Math.floor(viewport.height * outputScale)
                canvas.style.width = `${viewport.width}px`
                canvas.style.height = `${viewport.height}px`

                pageEl.querySelector(".pdf-viewer__canvas")?.remove()
                pageEl.prepend(canvas)

                const context = canvas.getContext("2d", { alpha: false })
                const transform = outputScale !== 1 ? [outputScale, 0, 0, outputScale, 0, 0] : null
                const renderTask = page.render({ canvasContext: context, viewport, transform })
                view.page = page
                view.viewport = viewport
                view.canvas = canvas
                view.renderTask = renderTask

                await renderTask.promise
                if (this.aborted || token !== this.pageTokens.get(num)) return

                const textLayerEl = pageEl.querySelector(".pdf-viewer__text-layer")
                textLayerEl.replaceChildren()
                pageEl.querySelector(".pdf-viewer__no-text")?.remove()
                const textContent = await page.getTextContent()
                if (this.aborted || token !== this.pageTokens.get(num)) return

                const textLayer = new this.pdfjsLib.TextLayer({
                    textContentSource: textContent,
                    container: textLayerEl,
                    viewport
                })
                view.textLayer = textLayer
                await textLayer.render()
                if (this.aborted || token !== this.pageTokens.get(num)) return

                const endOfContent = document.createElement("div")
                endOfContent.className = "endOfContent"
                textLayerEl.append(endOfContent)

                const hasSelectableText = textContent.items.some(item => (item.str || "").trim().length > 0)
                if (!hasSelectableText) {
                    const hint = document.createElement("div")
                    hint.className = "pdf-viewer__no-text"
                    hint.textContent = "This page has no selectable text."
                    pageEl.append(hint)
                }

                view.rendered = true
                view.textLayer = textLayer
                this.rememberRendered(num)
                this.renderPageHighlights(num)
                this.positionMarginNotes()
                await this.resolveCommentsOnPage(num)
                if (this.focusedCommentId != null) this.reportFocusedRect()
            } catch (error) {
                if (error?.name === "RenderingCancelledException" || error?.name === "AbortException") return
                console.error("PDF page render failed", error)
            } finally {
                if (this.pageViews.get(num) === view) view.rendering = false
            }
        })()
        view.renderPromise = renderPromise
        return renderPromise
    }

    ensurePageView(num) {
        let view = this.pageViews.get(num)
        if (!view) {
            view = { rendered: false, rendering: false, renderPromise: null, scale: null, renderTask: null, textLayer: null, canvas: null, page: null, viewport: null }
            this.pageViews.set(num, view)
        }
        return view
    }

    rememberRendered(num) {
        const index = this.renderedStack.indexOf(num)
        if (index !== -1) this.renderedStack.splice(index, 1)
        this.renderedStack.push(num)

        if (this.renderedStack.length <= MAX_RENDERED_PAGES) return
        const victim = this.renderedStack.find(candidate => !this.visiblePages.has(candidate))
        if (victim !== undefined && victim !== num) this.evictPage(victim)
    }

    evictPage(num) {
        const view = this.pageViews.get(num)
        if (!view) return
        try { view.renderTask?.cancel() } catch {}
        try { view.textLayer?.cancel() } catch {}
        view.canvas?.remove()
        const pageEl = this.pageElements.get(num)
        pageEl?.querySelector(".pdf-viewer__text-layer")?.replaceChildren()
        pageEl?.querySelector(".pdf-viewer__no-text")?.remove()
        view.rendered = false
        view.rendering = false
        view.renderPromise = null
        view.scale = null
        view.textLayer = null
        view.canvas = null
        this.renderedStack = this.renderedStack.filter(entry => entry !== num)
        this.pageTokens.set(num, (this.pageTokens.get(num) || 0) + 1)
    }

    // ---------- comments payload & highlights ----------
    loadCommentsFromPayload() {
        this.comments = []
        this.anchorData.clear()
        if (this.readonlyValue) return

        const source = this.element.querySelector("#comment_payload_source")
        if (!source) return

        try {
            const parsed = JSON.parse(source.textContent)
            const current = Array.isArray(parsed) ? parsed : (parsed.current || [])
            this.comments = current
                .filter(comment => comment && comment.start_block_id)
                .map(comment => {
                    const anchorData = parseAnchorData(comment.anchor_data)
                    return { ...comment, anchor_data: anchorData, rects: anchorRects({ anchor_data: anchorData }) }
                })
        } catch {
            this.comments = []
        }
    }

    placeableComments() {
        return this.comments.filter(comment => (comment.rects || []).length > 0)
    }

    renderPageHighlights(num) {
        const pageEl = this.pageElements.get(num)
        if (!pageEl) return
        const overlay = pageEl.querySelector(".pdf-viewer__highlight-layer")
        if (!overlay) return
        overlay.replaceChildren()

        for (const comment of this.placeableComments()) {
            const color = highlightColorFor(comment)
            for (const rect of comment.rects) {
                if (rect.page !== num) continue
                overlay.append(this.highlightRectElement(rect, comment, color))
            }
        }

        if (this.pendingSelection) {
            for (const rect of this.pendingSelection.rects) {
                if (rect.page !== num) continue
                overlay.append(this.selectionRectElement(rect, this.pendingSelectionColor))
            }
        }
    }

    highlightRectElement(rect, comment, color) {
        const el = document.createElement("div")
        el.className = `pdf-viewer__highlight-rect pdf-viewer__highlight-rect--${color}${this.activeId === comment.id ? " pdf-viewer__highlight-rect--active" : ""}`
        el.dataset.commentId = String(comment.id)
        el.style.left = `${rect.x * 100}%`
        el.style.top = `${rect.y * 100}%`
        el.style.width = `${rect.w * 100}%`
        el.style.height = `${rect.h * 100}%`
        return el
    }

    selectionRectElement(rect, color) {
        const el = document.createElement("div")
        el.className = `pdf-viewer__highlight-rect pdf-viewer__highlight-rect--selection pdf-viewer__highlight-rect--${color}`
        el.style.left = `${rect.x * 100}%`
        el.style.top = `${rect.y * 100}%`
        el.style.width = `${rect.w * 100}%`
        el.style.height = `${rect.h * 100}%`
        return el
    }

    renderAllHighlights() {
        this.pageElements.forEach((_, num) => this.renderPageHighlights(num))
    }

    dispatchMarksApplied() {
        if (this.readonlyValue) return
        const ordered = readingOrder(this.placeableComments())
        const ids = ordered.map(comment => comment.id)
        this.dispatch("marksApplied", { detail: { markedIds: ids, anchoredIds: ids } })
        this.renderMarginNotes()
    }

    reloadFromSource() {
        if (this.readonlyValue) return
        this.loadCommentsFromPayload()
        this.renderAllHighlights()
        this.renderMarginNotes()
        this.resolvePendingAnchors()
        this.dispatchMarksApplied()
        if (this.focusedCommentId != null && !this.comments.some(comment => comment.id === this.focusedCommentId)) {
            this.unfocusComment()
        } else if (this.focusedCommentId != null) {
            this.reportFocusedRect()
        }
    }

    // ---------- selection ----------
    pageAtPoint(clientX, clientY) {
        for (const [num, pageEl] of this.pageElements) {
            const rect = pageEl.getBoundingClientRect()
            if (clientX >= rect.left && clientX <= rect.right && clientY >= rect.top && clientY <= rect.bottom) {
                return { num, pageEl }
            }
        }
        return null
    }

    handleMouseDown(event) {
        if (this.readonlyValue || event.button !== 0) return
        if (!(event.target instanceof Element) || !event.target.closest(".pdf-viewer__page")) return
        this.dispatch("pointerdown")
        this.clearPendingSelectionState()
        if (this.activeId !== null || this.focusedCommentId !== null) {
            this.activeId = null
            this.focusedCommentId = null
            this.renderAllHighlights()
            this.renderMarginNotes()
        }
    }

    handleMouseUp(event) {
        if (this.readonlyValue) return
        if (!(event.target instanceof Element) || !this.pagesTarget.contains(event.target)) return
        if (event.target.closest(".pdf-viewer__toolbar")) return

        const selection = window.getSelection()
        if (!selection || selection.rangeCount === 0) return
        const quote = collapseWhitespace(selection.toString())
        if (!quote) return

        const range = selection.getRangeAt(0)
        if (!this.pagesTarget.contains(range.commonAncestorContainer)) return

        const clientRects = Array.from(range.getClientRects()).filter(rect => rect.width > 1 && rect.height > 1)
        if (clientRects.length === 0) return

        const groups = new Map()
        for (const rect of clientRects) {
            const target = this.pageAtPoint((rect.left + rect.right) / 2, (rect.top + rect.bottom) / 2)
            if (!target) continue
            if (!groups.has(target.num)) groups.set(target.num, { pageEl: target.pageEl, rects: [] })
            groups.get(target.num).rects.push(rect)
        }
        if (groups.size === 0) return

        const allRects = []
        for (const [num, group] of groups) {
            allRects.push(...normalizeRects(group.rects, group.pageEl, num))
        }
        if (allRects.length === 0) return

        const startPageNum = allRects[0].page
        const endPageNum = allRects[allRects.length - 1].page
        const startPageEl = this.pageElements.get(startPageNum)
        const endPageEl = this.pageElements.get(endPageNum)
        const { startOffset, endOffset } = computePageOffsets(range, startPageEl, endPageEl)
        const { prefixText, postfixText } = extractContext(range)

        const lastRect = clientRects[clientRects.length - 1]
        const paperRect = this.element.getBoundingClientRect()
        const left = lastRect.right - paperRect.left
        const top = lastRect.bottom - paperRect.top

        const anchorData = { kind: "text", rects: allRects }
        this.pendingSelection = {
            quote,
            page: startPageNum,
            rects: allRects,
            anchorData: JSON.stringify(anchorData)
        }
        this.pendingSelectionColor = DEFAULT_COLOR
        selection.removeAllRanges()

        this.renderAllHighlights()
        this.dispatch("selection", {
            detail: {
                blockIds: [`page-${startPageNum}`, `page-${endPageNum}`],
                startOffset,
                endOffset,
                selectedText: quote,
                prefixText,
                postfixText,
                anchorData: JSON.stringify(anchorData),
                left,
                top
            }
        })
    }

    clearPendingSelectionState() {
        this.pendingSelection = null
        this.pendingSelectionColor = DEFAULT_COLOR
    }

    setSelectionColor(event) {
        const color = event.detail?.color
        if (!PDF_HIGHLIGHT_COLORS.includes(color) || !this.pendingSelection) return
        this.pendingSelectionColor = color
        this.renderAllHighlights()
    }

    clearSelection() {
        this.clearPendingSelectionState()
        this.renderAllHighlights()
    }

    repositionPendingSelection() {
        if (!this.pendingSelection) return
        const last = this.pendingSelection.rects[this.pendingSelection.rects.length - 1]
        const pageEl = this.pageElements.get(last.page)
        if (!pageEl) return
        const box = pageEl.getBoundingClientRect()
        const paperBox = this.element.getBoundingClientRect()
        this.dispatch("selectionMoved", {
            detail: {
                left: box.left + (last.x + last.w) * box.width - paperBox.left,
                top: box.top + (last.y + last.h) * box.height - paperBox.top
            }
        })
    }

    // ---------- highlight clicking & popover ----------
    handleClick(event) {
        if (this.readonlyValue || this.pendingSelection) return
        if (!(event.target instanceof Element)) return
        const pageEl = event.target.closest(".pdf-viewer__page")
        if (!pageEl) return
        if (window.getSelection().toString().trim()) return

        const num = Number(pageEl.dataset.pageNumber)
        const box = pageEl.getBoundingClientRect()
        const x = (event.clientX - box.left) / box.width
        const y = (event.clientY - box.top) / box.height
        const hit = findCommentAtPoint(this.placeableComments(), num, x, y)

        if (hit) {
            this.openComment(hit.comment, hit.rect)
        } else if (this.activeId !== null || this.focusedCommentId !== null) {
            this.unfocusComment()
        }
    }

    handleMouseMove(event) {
        if (this.readonlyValue || this.pendingSelection) return
        if (!(event.target instanceof Element)) return
        const pageEl = event.target.closest(".pdf-viewer__page")
        if (!pageEl) {
            this.pagesTarget.style.cursor = ""
            return
        }
        const num = Number(pageEl.dataset.pageNumber)
        const box = pageEl.getBoundingClientRect()
        const x = (event.clientX - box.left) / box.width
        const y = (event.clientY - box.top) / box.height
        const hit = findCommentAtPoint(this.placeableComments(), num, x, y)
        this.pagesTarget.style.cursor = hit ? "pointer" : ""
    }

    viewportRectFor(pageNumber, rect) {
        const pageEl = this.pageElements.get(pageNumber)
        if (!pageEl) return null
        const box = pageEl.getBoundingClientRect()
        return {
            left: box.left + rect.x * box.width,
            top: box.top + rect.y * box.height,
            right: box.left + (rect.x + rect.w) * box.width,
            bottom: box.top + (rect.y + rect.h) * box.height
        }
    }

    openComment(comment, rect) {
        this.activeId = comment.id
        this.focusedCommentId = comment.id
        this.renderAllHighlights()
        this.renderMarginNotes()
        const viewportRect = this.viewportRectFor(rect.page, rect)
        this.dispatch("markClick", { detail: { commentId: comment.id, rect: viewportRect } })
    }

    unfocusComment() {
        this.focusedCommentId = null
        this.activeId = null
        this.renderAllHighlights()
        this.renderMarginNotes()
    }

    previewCommentColor(event) {
        const { commentId, color } = event.detail ?? {}
        if (!Number.isInteger(commentId) || !PDF_HIGHLIGHT_COLORS.includes(color)) return
        const comment = this.comments.find(entry => entry.id === commentId)
        if (!comment) return
        comment.highlight_color = color
        this.renderAllHighlights()
        this.renderMarginNotes()
    }

    scrollToComment(event) {
        const commentId = event.detail?.commentId
        if (!Number.isInteger(commentId)) return
        const comment = this.comments.find(entry => entry.id === commentId)
        if (!comment) return
        this.activeId = commentId
        this.focusedCommentId = commentId
        this.renderAllHighlights()
        this.renderMarginNotes()

        const first = (comment.rects || [])[0]
        if (!first) return
        this.scrollToRect(first)
        this.renderPage(first.page)
        requestAnimationFrame(() => {
            this.reportFocusedRect()
            setTimeout(() => this.reportFocusedRect(), 320)
        })
    }

    scrollToRect(rect) {
        const pageEl = this.pageElements.get(rect.page)
        if (!pageEl) return
        const box = pageEl.getBoundingClientRect()
        const targetY = window.scrollY + box.top + rect.y * box.height - window.innerHeight * 0.34
        window.scrollTo({ top: Math.max(0, targetY), behavior: "smooth" })
    }

    reportFocusedRect() {
        if (this.focusedCommentId == null || this.readonlyValue) return
        const comment = this.comments.find(entry => entry.id === this.focusedCommentId)
        if (!comment) {
            this.dispatch("markRect", { detail: { commentId: this.focusedCommentId, rect: null } })
            return
        }

        let visibleRect = null
        for (const rect of (comment.rects || [])) {
            const viewport = this.viewportRectFor(rect.page, rect)
            if (!viewport) continue
            if (viewport.bottom > 0 && viewport.top < window.innerHeight) {
                visibleRect = viewport
                break
            }
        }
        this.dispatch("markRect", { detail: { commentId: this.focusedCommentId, rect: visibleRect } })
    }

    // ---------- re-anchoring comments on PDF text ----------
    async resolvePendingAnchors() {
        if (this.readonlyValue || !this.pdfDocument) return
        const pending = this.comments.filter(comment =>
            (comment.rects || []).length === 0 &&
            collapseWhitespace(comment.selected_text) &&
            !this.resolutionState.has(comment.id)
        )
        if (pending.length === 0) return

        for (const comment of pending) {
            if (this.aborted) return
            if (this.resolutionState.has(comment.id)) continue
            this.resolutionState.set(comment.id, { status: "searching" })
            const candidate = await this.findQuoteCandidate(comment)
            if (this.aborted) return
            const wentAway = !this.comments.some(entry => entry.id === comment.id)
            if (wentAway) continue

            if (candidate) {
                this.resolutionState.set(comment.id, { status: "waiting-page", page: candidate.page })
                const pageEl = this.pageElements.get(candidate.page)
                if (pageEl && this.pageViews.get(candidate.page)?.rendered) {
                    await this.resolveCommentsOnPage(candidate.page)
                } else if (pageEl) {
                    this.renderPage(candidate.page)
                }
            } else if (parseAnchorData(comment.anchor_data)?.reanchor_version_id) {
                this.resolutionState.set(comment.id, { status: "failed" })
                await this.failReanchor(comment)
            } else {
                this.resolutionState.set(comment.id, { status: "unmatched" })
            }
        }
    }

    async compactPageText(pageNumber) {
        if (this.pageTextCache.has(pageNumber)) return this.pageTextCache.get(pageNumber)
        const page = await this.pdfDocument.getPage(pageNumber)
        const content = await page.getTextContent()
        const text = compactText(content.items.map(item => item.str || "").join(""))
        this.pageTextCache.set(pageNumber, text)
        return text
    }

    async findQuoteCandidate(comment) {
        const target = compactText(comment.selected_text)
        if (!target) return null
        const prefix = compactText(comment.prefix_text)
        const postfix = compactText(comment.postfix_text)
        const matches = []

        for (let page = 1; page <= this.numPages; page++) {
            const text = await this.compactPageText(page)
            let from = 0
            while (matches.length < 20) {
                const position = text.indexOf(target, from)
                if (position === -1) break
                let score = 0
                if (prefix || postfix) {
                    const before = text.slice(Math.max(0, position - 60), position)
                    const after = text.slice(position + target.length, position + target.length + 60)
                    if (prefix) {
                        const tail = prefix.slice(-24)
                        if (tail && before.endsWith(tail)) score += 2
                        else if (tail && before.includes(tail)) score += 1
                    }
                    if (postfix) {
                        const head = postfix.slice(0, 24)
                        if (head && after.startsWith(head)) score += 2
                        else if (head && after.includes(head)) score += 1
                    }
                }
                matches.push({ page, score })
                from = position + 1
            }
            if (matches.length >= 20) break
        }
        if (matches.length === 0) return null

        let pool = matches
        if (prefix || postfix) {
            const best = Math.max(...matches.map(match => match.score))
            if (best > 0) pool = matches.filter(match => match.score === best)
        }
        if (pool.length !== 1) return null
        return { page: pool[0].page }
    }

    async resolveCommentsOnPage(pageNumber) {
        if (this.readonlyValue || !this.pdfDocument) return
        const pageEl = this.pageElements.get(pageNumber)
        if (!pageEl) return

        for (const comment of this.comments) {
            if ((comment.rects || []).length > 0) continue
            if (!collapseWhitespace(comment.selected_text)) continue
            const state = this.resolutionState.get(comment.id)
            if (state?.status === "resolved" || state?.status === "failed" || state?.status === "unmatched") continue
            if (state?.status === "waiting-page" && state.page !== pageNumber) continue
            if (!state || state.status === "searching") {
                const preferred = pageNumberOf(comment.start_block_id)
                if (preferred && preferred !== pageNumber) continue
            }

            const rects = locateQuoteInPage(pageEl, comment.selected_text, pageNumber, {
                prefixText: comment.prefix_text || "",
                postfixText: comment.postfix_text || ""
            })
            if (rects && rects.length > 0) {
                await this.applyResolvedRects(comment, pageNumber, rects)
            } else if (state?.status === "waiting-page") {
                if (parseAnchorData(comment.anchor_data)?.reanchor_version_id) {
                    this.resolutionState.set(comment.id, { status: "failed" })
                    await this.failReanchor(comment)
                } else {
                    this.resolutionState.set(comment.id, { status: "unmatched" })
                }
            }
        }
    }

    async applyResolvedRects(comment, pageNumber, rects) {
        const previous = parseAnchorData(comment.anchor_data) || {}
        const nextAnchor = { ...previous, kind: "text", rects }
        delete nextAnchor.reanchor_version_id

        comment.rects = rects
        comment.anchor_data = nextAnchor
        comment.start_block_id = `page-${pageNumber}`
        comment.end_block_id = `page-${pageNumber}`
        this.resolutionState.set(comment.id, { status: "resolved" })

        this.renderPageHighlights(pageNumber)
        this.renderAllHighlights()
        this.renderMarginNotes()
        this.dispatchMarksApplied()
        this.reportFocusedRect()

        const token = this.csrfToken()
        const body = new URLSearchParams({
            anchor_data: JSON.stringify(nextAnchor),
            start_block_id: `page-${pageNumber}`,
            end_block_id: `page-${pageNumber}`
        })
        if (Number.isInteger(comment.start_offset)) body.set("start_offset", String(comment.start_offset))
        if (Number.isInteger(comment.end_offset)) body.set("end_offset", String(comment.end_offset))

        try {
            await fetch(`/documents/${this.documentIdValue}/comments/${comment.id}`, {
                method: "PATCH",
                headers: {
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Accept": "text/vnd.turbo-stream.html",
                    ...(token ? { "X-CSRF-Token": token } : {})
                },
                body
            })
        } catch (error) {
            console.error("Failed to save rebuilt PDF anchor", error)
        }
    }

    async failReanchor(comment) {
        const token = this.csrfToken()
        const previousVersionId = parseAnchorData(comment.anchor_data)?.reanchor_version_id
        try {
            await fetch(`/documents/${this.documentIdValue}/comments/${comment.id}/reanchor`, {
                method: "PATCH",
                headers: {
                    "Content-Type": "application/json",
                    "Accept": "application/json",
                    ...(token ? { "X-CSRF-Token": token } : {})
                },
                body: JSON.stringify({ failed: true, previous_version_id: previousVersionId })
            })
        } catch (error) {
            console.error("Failed to move unmatched PDF comment to previous comments", error)
        }
        this.comments = this.comments.filter(entry => entry.id !== comment.id)
        this.resolutionState.delete(comment.id)
        if (this.activeId === comment.id) this.activeId = null
        if (this.focusedCommentId === comment.id) {
            this.focusedCommentId = null
            this.dispatch("markRect", { detail: { commentId: comment.id, rect: null } })
        }
        this.renderAllHighlights()
        this.renderMarginNotes()
        this.dispatchMarksApplied()
    }

    // ---------- margin notes ----------
    renderMarginNotes() {
        if (!this.hasNotesTarget) return
        const notes = this.notesTarget
        notes.replaceChildren()

        if (this.readonlyValue) return
        const comments = readingOrder(this.placeableComments())
        if (comments.length === 0) {
            const empty = document.createElement("p")
            empty.className = "pdf-notes__empty"
            empty.textContent = "Select text on a page to add a highlight or note."
            notes.append(empty)
            return
        }

        for (const comment of comments) {
            const color = highlightColorFor(comment)
            const card = document.createElement("button")
            card.type = "button"
            card.className = `pdf-notes__card pdf-notes__card--${color}${this.activeId === comment.id ? " pdf-notes__card--active" : ""}`
            card.dataset.commentId = String(comment.id)

            const meta = document.createElement("span")
            meta.className = "pdf-notes__meta"
            const pageBadge = document.createElement("span")
            pageBadge.className = "pdf-notes__page"
            pageBadge.textContent = `p. ${comment.rects[0]?.page ?? commentPageNumber(comment) ?? 1}`
            const dot = document.createElement("span")
            dot.className = "pdf-notes__dot"
            dot.setAttribute("aria-hidden", "true")
            meta.append(pageBadge, dot)

            const quote = document.createElement("span")
            quote.className = "pdf-notes__quote"
            quote.textContent = `“${comment.selected_text || ""}”`

            const body = document.createElement("span")
            const trimmed = (comment.content || "").trim()
            body.className = `pdf-notes__body${trimmed ? "" : " pdf-notes__body--empty"}`
            body.textContent = trimmed || "Highlight only"

            card.append(meta, quote, body)
            card.addEventListener("click", () => this.openFromMargin(comment))
            notes.append(card)
        }
        this.positionMarginNotes()
    }

    positionMarginNotes() {
        if (!this.hasNotesTarget || this.readonlyValue) return
        if (this.marginFrame) cancelAnimationFrame(this.marginFrame)
        this.marginFrame = requestAnimationFrame(() => {
            this.marginFrame = null
            const notes = this.notesTarget
            if (!notes.isConnected || notes.hidden) return
            const notesRect = notes.getBoundingClientRect()
            if (notesRect.width === 0) return
            const cards = Array.from(notes.querySelectorAll(".pdf-notes__card"))
            let lastBottom = 0
            for (const card of cards) {
                const id = Number(card.dataset.commentId)
                const comment = this.comments.find(entry => entry.id === id)
                const first = (comment?.rects || [])[0]
                if (!first) continue
                const pageEl = this.pageElements.get(first.page)
                if (!pageEl) continue
                const pageRect = pageEl.getBoundingClientRect()
                let top = pageRect.top - notesRect.top + first.y * pageRect.height - 4
                top = Math.max(0, top)
                if (top < lastBottom + 12) top = lastBottom + 12
                card.style.top = `${Math.round(top)}px`
                lastBottom = top + card.offsetHeight
            }
        })
    }

    openFromMargin(comment) {
        if (!comment || (comment.rects || []).length === 0) return
        const first = comment.rects[0]
        this.scrollToRect(first)
        this.renderPage(first.page)
        this.openComment(comment, first)
        requestAnimationFrame(() => {
            this.reportFocusedRect()
            setTimeout(() => this.reportFocusedRect(), 320)
        })
    }

    // ---------- outline ----------
    async loadOutline() {
        try {
            const outline = await this.pdfDocument.getOutline()
            if (!outline || outline.length === 0) return
            const entries = []
            const walk = async (items, level) => {
                for (const item of items) {
                    let page = null
                    try {
                        page = await this.resolveDestinationPage(item.dest)
                    } catch {
                        page = null
                    }
                    if (page) entries.push({ title: item.title || "Untitled", page, level })
                    if (Array.isArray(item.items) && item.items.length > 0) {
                        await walk(item.items, level + 1)
                    }
                }
            }
            await walk(outline, 1)
            if (entries.length > 0) {
                document.dispatchEvent(new CustomEvent("pdf-viewer:outline", { detail: { entries } }))
            }
        } catch (error) {
            console.warn("PDF outline unavailable", error)
        }
    }

    async resolveDestinationPage(dest) {
        let explicit = dest
        if (typeof dest === "string") explicit = await this.pdfDocument.getDestination(dest)
        if (!Array.isArray(explicit) || explicit.length === 0) return null
        const ref = explicit[0]
        if (typeof ref === "number") return ref + 1
        if (ref == null) return null
        const index = await this.pdfDocument.getPageIndex(ref)
        return Number.isInteger(index) ? index + 1 : null
    }

    // ---------- scroll, resize, keys ----------
    onScroll() {
        if (this.scrollTick) return
        this.scrollTick = true
        requestAnimationFrame(() => {
            this.scrollTick = false
            this.updatePageCounter()
            if (this.focusedCommentId != null) this.reportFocusedRect()
            if (this.pendingSelection) this.repositionPendingSelection()
        })
    }

    updatePageCounter() {
        if (!this.pageElements.size) return
        let current = 1
        const probe = PAGE_TOP_OFFSET
        for (const [num, pageEl] of this.pageElements) {
            if (pageEl.getBoundingClientRect().top <= probe) current = num
            else break
        }
        if (current !== this.currentPage) {
            this.currentPage = current
            document.dispatchEvent(new CustomEvent("pdf-viewer:pageChange", { detail: { page: current } }))
        }
        if (this.hasPageInputTarget && document.activeElement !== this.pageInputTarget) {
            this.pageInputTarget.value = String(current)
        }
    }

    onResize() {
        clearTimeout(this.resizeTimer)
        this.resizeTimer = setTimeout(() => {
            if (!this.basePageSize) return
            if (this.zoomMode === "fit-width" || this.zoomMode === "fit-page") {
                const anchor = this.captureScrollAnchor()
                const next = this.scaleForMode()
                if (Math.abs(next - this.zoom) > 0.002) {
                    this.zoom = next
                    this.rerenderAtNewZoom(anchor)
                } else {
                    this.renderMarginNotes()
                }
            } else {
                this.renderMarginNotes()
            }
        }, 120)
    }

    handleKeydown(event) {
        const target = event.target
        const typing = target instanceof HTMLElement && (
            target.tagName === "INPUT" ||
            target.tagName === "TEXTAREA" ||
            target.tagName === "SELECT" ||
            target.isContentEditable
        )
        if (typing) return
        if (!(event.metaKey || event.ctrlKey) || event.altKey) return

        if (event.key === "=" || event.key === "+") {
            event.preventDefault()
            this.zoomIn()
        } else if (event.key === "-") {
            event.preventDefault()
            this.zoomOut()
        } else if (event.key === "0") {
            event.preventDefault()
            this.fitWidth()
        }
    }
}