import { Controller } from "@hotwired/stimulus"
import {
  collapseWhitespace,
  computePageOffsets,
  extractContext,
  normalizeRects
} from "utils/pdf_anchors"
import { PdfHighlightLayer } from "utils/pdf/highlights"
import { extractPdfOutline } from "utils/pdf/outline"
import { PdfCommentReanchorer } from "utils/pdf/reanchorer"
import { PdfPageRenderer } from "utils/pdf/renderer"

export default class extends Controller {
  static targets = ["status", "pages", "scroller"]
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
    this.pdfDocument = null
    this.loadingTask = null
    this.scrollTick = false
    this.hoverTick = false
    this.pendingHoverEvent = null
    this.resizeTimer = null

    this.highlights = new PdfHighlightLayer()
    this.renderer = new PdfPageRenderer({
      pagesEl: this.pagesTarget,
      scrollerEl: this.scrollerTarget,
      onPageRendered: num => this.handlePageRendered(num),
      onStateChange: () => this.notifyToolbarState()
    })
    this.reanchorer = this.readonlyValue ? null : new PdfCommentReanchorer({
      documentId: this.documentIdValue,
      renderer: this.renderer,
      highlights: this.highlights,
      csrfToken: () => this.csrfToken(),
      onAnchorApplied: pageNumber => {
        this.highlights.renderPage(this.renderer.pageElement(pageNumber), pageNumber)
        this.dispatchMarksApplied()
        this.reportFocusedRect()
      },
      onCommentRemoved: commentId => this.removeCommentLocally(commentId)
    })

    this.loadCommentsFromPayload()
    this.bindEvents()
    this.showStatus("loading", "Loading PDF…")
    this.openDocument()
  }

  disconnect() {
    this.aborted = true
    this.abortController?.abort()
    clearTimeout(this.resizeTimer)
    this.reanchorer?.destroy()
    this.renderer?.destroy()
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
    document.addEventListener("pdf-viewer:toolbar-ready", () => this.notifyToolbarState(), { signal })
    document.addEventListener("pdf-viewer:zoom-in", () => this.renderer.zoomIn(), { signal })
    document.addEventListener("pdf-viewer:zoom-out", () => this.renderer.zoomOut(), { signal })
    document.addEventListener("pdf-viewer:fit-width", () => this.renderer.fitWidth(), { signal })
    document.addEventListener("pdf-viewer:fit-page", () => this.renderer.fitPage(), { signal })
    document.addEventListener("pdf-viewer:jump-to-page", event => {
      const page = Number(event.detail?.page)
      if (Number.isFinite(page)) this.renderer.scrollToPageNumber(page)
    }, { signal })
  }

  csrfToken() {
    return document.querySelector('meta[name="csrf-token"]')?.content
  }

  async openDocument() {
    try {
      const pdfjsLib = await import("pdfjs-dist")
      if (this.aborted) return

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
      const attached = await this.renderer.attachDocument(pdfjsLib, pdfDocument)
      if (!attached || this.aborted) return

      this.showStatus(null)
      this.notifyToolbarState()
      this.persistPageCount()
      this.loadOutline()
      this.reanchorer?.resolvePending()
      this.dispatchMarksApplied()
    } catch (error) {
      if (this.aborted) return
      this.showError(error)
    }
  }

  async handlePageRendered(num) {
    this.highlights.renderPage(this.renderer.pageElement(num), num)
    await this.reanchorer?.resolveOnPage(num)
    if (this.highlights.focusedCommentId != null) this.reportFocusedRect()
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
    if (this.readonlyValue || !this.metadataUrlValue || !this.renderer.numPages) return
    const token = this.csrfToken()
    fetch(this.metadataUrlValue, {
      method: "PATCH",
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
        ...(token ? { "X-CSRF-Token": token } : {})
      },
      body: JSON.stringify({ page_count: this.renderer.numPages })
    }).catch(() => {})
  }

  notifyToolbarState() {
    document.dispatchEvent(new CustomEvent("pdf-viewer:state", {
      detail: {
        page: this.renderer.currentPage,
        total: this.renderer.numPages,
        zoom: this.renderer.zoom,
        zoomMode: this.renderer.zoomMode
      }
    }))
  }

  scrollToPage(event) {
    const page = event?.detail?.page ?? event
    if (!Number.isFinite(Number(page))) return
    this.renderer.scrollToPageNumber(Number(page), { behavior: "smooth" })
  }

  loadCommentsFromPayload() {
    if (this.readonlyValue) return
    this.highlights.loadFromPayload(this.element.querySelector("#comment_payload_source"))
  }

  dispatchMarksApplied() {
    if (this.readonlyValue) return
    const ids = this.highlights.orderedMarkedIds()
    this.dispatch("marksApplied", { detail: { markedIds: ids, anchoredIds: ids } })
  }

  reloadFromSource() {
    if (this.readonlyValue) return
    this.loadCommentsFromPayload()
    this.highlights.renderDirtyPages(this.renderer.pageElements)
    this.reanchorer?.resolvePending()
    this.dispatchMarksApplied()

    if (this.highlights.focusedCommentId != null && !this.highlights.findById(this.highlights.focusedCommentId)) {
      this.unfocusComment()
    } else if (this.highlights.focusedCommentId != null) {
      this.reportFocusedRect()
    }
  }

  removeCommentLocally(commentId) {
    const comment = this.highlights.findById(commentId)
    const affected = new Set(this.highlights.commentPages(comment))
    this.highlights.comments = this.highlights.comments.filter(entry => entry.id !== commentId)
    this.highlights.rebuildIndexes()
    if (this.highlights.activeId === commentId) this.highlights.activeId = null
    if (this.highlights.focusedCommentId === commentId) {
      this.highlights.focusedCommentId = null
      this.dispatch("markRect", { detail: { commentId, rect: null } })
    }
    this.highlights.renderPages(this.renderer.pageElements, affected)
    this.dispatchMarksApplied()
  }

  handleMouseDown(event) {
    if (this.readonlyValue || event.button !== 0) return
    if (!(event.target instanceof Element) || !event.target.closest(".pdf-viewer__page")) return
    this.dispatch("pointerdown")

    const affected = this.highlights.clearPendingSelection()
    if (this.highlights.activeId !== null || this.highlights.focusedCommentId !== null) {
      for (const page of this.highlights.clearActive()) affected.add(page)
    }
    this.highlights.renderPages(this.renderer.pageElements, affected)
  }

  handleMouseUp(event) {
    if (this.readonlyValue) return
    if (!(event.target instanceof Element) || !this.pagesTarget.contains(event.target)) return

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
      const target = this.renderer.pageAtPoint((rect.left + rect.right) / 2, (rect.top + rect.bottom) / 2)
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
    const startPageEl = this.renderer.pageElement(startPageNum)
    const endPageEl = this.renderer.pageElement(endPageNum)
    const { startOffset, endOffset } = computePageOffsets(range, startPageEl, endPageEl)
    const { prefixText, postfixText } = extractContext(range, startPageEl, endPageEl)

    const lastRect = clientRects[clientRects.length - 1]
    const paperRect = this.element.getBoundingClientRect()
    const left = lastRect.right - paperRect.left
    const top = lastRect.bottom - paperRect.top

    const anchorData = { kind: "text", rects: allRects }
    const affected = this.highlights.setPendingSelection({
      quote,
      page: startPageNum,
      rects: allRects,
      anchorData: JSON.stringify(anchorData)
    })
    selection.removeAllRanges()

    this.highlights.renderPages(this.renderer.pageElements, affected)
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

  setSelectionColor(event) {
    const affected = this.highlights.setPendingSelectionColor(event.detail?.color)
    this.highlights.renderPages(this.renderer.pageElements, affected)
  }

  clearSelection() {
    const affected = this.highlights.clearPendingSelection()
    this.highlights.renderPages(this.renderer.pageElements, affected)
  }

  repositionPendingSelection() {
    const pending = this.highlights.pendingSelection
    if (!pending) return
    const last = pending.rects[pending.rects.length - 1]
    const pageEl = this.renderer.pageElement(last.page)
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

  handleClick(event) {
    if (this.readonlyValue || this.highlights.pendingSelection) return
    if (!(event.target instanceof Element)) return
    const pageEl = event.target.closest(".pdf-viewer__page")
    if (!pageEl) return
    if (window.getSelection().toString().trim()) return

    const num = Number(pageEl.dataset.pageNumber)
    const box = pageEl.getBoundingClientRect()
    const x = (event.clientX - box.left) / box.width
    const y = (event.clientY - box.top) / box.height
    const hit = this.highlights.findAtPoint(num, x, y)

    if (hit) {
      this.openComment(hit.comment, hit.rect)
    } else if (this.highlights.activeId !== null || this.highlights.focusedCommentId !== null) {
      this.unfocusComment()
    }
  }

  handleMouseMove(event) {
    if (this.readonlyValue || this.highlights.pendingSelection) return
    this.pendingHoverEvent = event
    if (this.hoverTick) return

    this.hoverTick = true
    requestAnimationFrame(() => {
      this.hoverTick = false
      const latest = this.pendingHoverEvent
      this.pendingHoverEvent = null
      if (!latest || !(latest.target instanceof Element)) return

      const pageEl = latest.target.closest(".pdf-viewer__page")
      if (!pageEl) {
        this.pagesTarget.style.cursor = ""
        return
      }
      const num = Number(pageEl.dataset.pageNumber)
      if (!this.highlights.hasCommentsOnPage(num)) {
        this.pagesTarget.style.cursor = ""
        return
      }
      const box = pageEl.getBoundingClientRect()
      const x = (latest.clientX - box.left) / box.width
      const y = (latest.clientY - box.top) / box.height
      const hit = this.highlights.findAtPoint(num, x, y)
      this.pagesTarget.style.cursor = hit ? "pointer" : ""
    })
  }

  openComment(comment, rect) {
    const affected = this.highlights.setActive(comment.id)
    this.highlights.renderPages(this.renderer.pageElements, affected)
    const viewportRect = this.highlights.viewportRectFor(this.renderer.pageElement(rect.page), rect)
    this.dispatch("markClick", { detail: { commentId: comment.id, rect: viewportRect } })
  }

  unfocusComment() {
    const affected = this.highlights.clearActive()
    this.highlights.renderPages(this.renderer.pageElements, affected)
  }

  previewCommentColor(event) {
    const { commentId, color } = event.detail ?? {}
    const affected = this.highlights.previewColor(commentId, color)
    this.highlights.renderPages(this.renderer.pageElements, affected)
  }

  scrollToComment(event) {
    const commentId = event.detail?.commentId
    if (!Number.isInteger(commentId)) return
    const comment = this.highlights.findById(commentId)
    if (!comment) return

    const affected = this.highlights.setActive(commentId)
    this.highlights.renderPages(this.renderer.pageElements, affected)

    const first = (comment.rects || [])[0]
    if (!first) return
    this.renderer.scrollToRect(first)
    this.renderer.renderPage(first.page)
    requestAnimationFrame(() => {
      this.reportFocusedRect()
      setTimeout(() => this.reportFocusedRect(), 320)
    })
  }

  reportFocusedRect() {
    if (this.highlights.focusedCommentId == null || this.readonlyValue) return
    const detail = this.highlights.visibleRectForFocused(this.renderer.pageElements)
    this.dispatch("markRect", { detail })
  }

  async loadOutline() {
    try {
      const entries = await extractPdfOutline(this.pdfDocument)
      if (!this.aborted && entries.length > 0) {
        document.dispatchEvent(new CustomEvent("pdf-viewer:outline", { detail: { entries } }))
      }
    } catch (error) {
      console.warn("PDF outline unavailable", error)
    }
  }

  onScroll() {
    if (this.scrollTick) return
    this.scrollTick = true
    requestAnimationFrame(() => {
      this.scrollTick = false
      if (this.renderer.updateCurrentPage()) {
        document.dispatchEvent(new CustomEvent("pdf-viewer:pageChange", { detail: { page: this.renderer.currentPage } }))
        this.notifyToolbarState()
      }
      if (this.highlights.focusedCommentId != null) this.reportFocusedRect()
      if (this.highlights.pendingSelection) this.repositionPendingSelection()
    })
  }

  onResize() {
    clearTimeout(this.resizeTimer)
    this.resizeTimer = setTimeout(() => this.renderer.handleResize(), 120)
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
      this.renderer.zoomIn()
    } else if (event.key === "-") {
      event.preventDefault()
      this.renderer.zoomOut()
    } else if (event.key === "0") {
      event.preventDefault()
      this.renderer.fitWidth()
    }
  }
}
