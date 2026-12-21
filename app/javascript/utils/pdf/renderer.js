const MAX_RENDERED_PAGES = 12
const MAX_CANVAS_PIXELS = 16_777_216
const MIN_ZOOM = 0.4
const MAX_ZOOM = 3
const ZOOM_FACTOR = 1.1
const PAGE_OBSERVER_MARGIN = "700px 0px"
const PAGE_TOP_OFFSET = 116

export class PdfPageRenderer {
  constructor({ pagesEl, scrollerEl, onPageRendered, onStateChange }) {
    this.pagesEl = pagesEl
    this.scrollerEl = scrollerEl
    this.onPageRendered = onPageRendered
    this.onStateChange = onStateChange

    this.pdfjsLib = null
    this.pdfDocument = null
    this.aborted = false
    this.pageElements = new Map()
    this.pageSizes = new Map()
    this.pageViews = new Map()
    this.pageTokens = new Map()
    this.renderedStack = []
    this.visiblePages = new Set()
    this.observer = null
    this.zoomMode = "fit-width"
    this.zoom = 1
    this.currentPage = 1
    this.basePageSize = null
    this.numPages = 0
  }

  async attachDocument(pdfjsLib, pdfDocument) {
    this.pdfjsLib = pdfjsLib
    this.pdfDocument = pdfDocument
    this.numPages = pdfDocument.numPages

    const firstPage = await pdfDocument.getPage(1)
    if (this.aborted) return false

    const baseViewport = firstPage.getViewport({ scale: 1 })
    this.basePageSize = { width: baseViewport.width, height: baseViewport.height }
    this.pageSizes.set(1, { ...this.basePageSize })

    this.zoom = this.scaleForMode()
    this.buildPageElements()
    this.observePages()
    this.renderNearbyPages()
    this.updateCurrentPage()
    return true
  }

  destroy() {
    this.aborted = true
    this.observer?.disconnect()
    this.observer = null
    this.pageViews.forEach(view => this.disposeViewResources(view))
    this.pageViews.clear()
    this.renderedStack = []
    this.visiblePages.clear()
    this.pdfDocument = null
  }

  isPageRendered(num) {
    return Boolean(this.pageViews.get(num)?.rendered)
  }

  pageElement(num) {
    return this.pageElements.get(num) || null
  }

  pageAtPoint(clientX, clientY) {
    for (const [num, pageEl] of this.pageElements) {
      const rect = pageEl.getBoundingClientRect()
      if (clientX >= rect.left && clientX <= rect.right && clientY >= rect.top && clientY <= rect.bottom) {
        return { num, pageEl }
      }
    }
    return null
  }

  scaleForMode() {
    if (!this.basePageSize) return 1
    const width = Math.max(240, this.scrollerEl.clientWidth - 48)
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
    this.pagesEl.replaceChildren()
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
      this.pagesEl.append(pageEl)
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

  captureScrollAnchor() {
    if (!this.pageElements.size) return null
    const anchorY = PAGE_TOP_OFFSET
    let chosen = null
    for (const [num, pageEl] of this.pageElements) {
      const rect = pageEl.getBoundingClientRect()
      if (rect.bottom >= anchorY && rect.top <= anchorY) {
        chosen = { num, rect }
        break
      }
    }
    if (!chosen) {
      return this.pageElements.has(1) ? { num: 1, fraction: 0 } : null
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

  handleResize() {
    if (!this.basePageSize) return
    if (this.zoomMode !== "fit-width" && this.zoomMode !== "fit-page") return

    const anchor = this.captureScrollAnchor()
    const next = this.scaleForMode()
    if (Math.abs(next - this.zoom) > 0.002) {
      this.zoom = next
      this.rerenderAtNewZoom(anchor)
    }
  }

  rerenderAtNewZoom(anchor) {
    this.pageViews.forEach((view, num) => {
      this.disposeViewResources(view)
      this.pageTokens.set(num, (this.pageTokens.get(num) || 0) + 1)
      view.rendered = false
      view.rendering = false
      view.renderPromise = null
      view.scale = null
      const pageEl = this.pageElements.get(num)
      pageEl?.querySelector(".pdf-viewer__text-layer")?.replaceChildren()
      pageEl?.querySelector(".pdf-viewer__no-text")?.remove()
    })
    this.renderedStack = []
    this.visiblePages.clear()
    for (const [num, pageEl] of this.pageElements) {
      this.applyPageGeometry(pageEl, num)
    }
    this.restoreScrollAnchor(anchor)
    this.renderNearbyPages()
    this.updateCurrentPage()
    this.onStateChange?.()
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

  scrollToPageNumber(page, { behavior = "smooth" } = {}) {
    const clamped = Math.max(1, Math.min(this.numPages || 1, page))
    const pageEl = this.pageElements.get(clamped)
    if (!pageEl) return
    const rect = pageEl.getBoundingClientRect()
    window.scrollTo({ top: Math.max(0, window.scrollY + rect.top - PAGE_TOP_OFFSET + 12), behavior })
    this.currentPage = clamped
    this.onStateChange?.()
  }

  scrollToRect(rect) {
    const pageEl = this.pageElements.get(rect.page)
    if (!pageEl) return
    const box = pageEl.getBoundingClientRect()
    const targetY = window.scrollY + box.top + rect.y * box.height - window.innerHeight * 0.34
    window.scrollTo({ top: Math.max(0, targetY), behavior: "smooth" })
  }

  updateCurrentPage() {
    if (!this.pageElements.size) return false
    let current = 1
    for (const [num, pageEl] of this.pageElements) {
      if (pageEl.getBoundingClientRect().top <= PAGE_TOP_OFFSET) current = num
      else break
    }
    if (current !== this.currentPage) {
      this.currentPage = current
      return true
    }
    return false
  }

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
      return Promise.resolve(this.onPageRendered?.(num))
    }
    if (view?.rendering && view.scale === this.zoom && view.renderPromise) {
      return view.renderPromise
    }

    const token = (this.pageTokens.get(num) || 0) + 1
    this.pageTokens.set(num, token)
    if (view) this.cancelTasks(view)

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

        const rawOutputScale = window.devicePixelRatio || 1
        const basePixels = Math.max(1, viewport.width * viewport.height)
        const outputScale = Math.min(rawOutputScale, Math.sqrt(MAX_CANVAS_PIXELS / basePixels))
        const canvas = document.createElement("canvas")
        canvas.className = "pdf-viewer__canvas"
        canvas.width = Math.max(1, Math.floor(viewport.width * outputScale))
        canvas.height = Math.max(1, Math.floor(viewport.height * outputScale))
        canvas.style.width = `${viewport.width}px`
        canvas.style.height = `${viewport.height}px`

        const previousCanvas = pageEl.querySelector(".pdf-viewer__canvas")
        if (previousCanvas) {
          previousCanvas.width = 0
          previousCanvas.height = 0
          previousCanvas.remove()
        }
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
        this.rememberRendered(num)
        await this.onPageRendered?.(num)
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
      view = {
        rendered: false,
        rendering: false,
        renderPromise: null,
        scale: null,
        renderTask: null,
        textLayer: null,
        canvas: null,
        page: null,
        viewport: null
      }
      this.pageViews.set(num, view)
    }
    return view
  }

  rememberRendered(num) {
    const index = this.renderedStack.indexOf(num)
    if (index !== -1) this.renderedStack.splice(index, 1)
    this.renderedStack.push(num)

    while (this.renderedStack.length > MAX_RENDERED_PAGES) {
      const victim = this.renderedStack.find(candidate => candidate !== num && !this.visiblePages.has(candidate))
      if (victim === undefined) break
      this.evictPage(victim)
    }
  }

  evictPage(num) {
    const view = this.pageViews.get(num)
    if (!view) return

    this.disposeViewResources(view)
    const pageEl = this.pageElements.get(num)
    pageEl?.querySelector(".pdf-viewer__text-layer")?.replaceChildren()
    pageEl?.querySelector(".pdf-viewer__no-text")?.remove()

    view.rendered = false
    view.rendering = false
    view.renderPromise = null
    view.scale = null
    view.viewport = null
    this.renderedStack = this.renderedStack.filter(entry => entry !== num)
    this.pageTokens.set(num, (this.pageTokens.get(num) || 0) + 1)
  }

  cancelTasks(view) {
    try { view.renderTask?.cancel() } catch {}
    try { view.textLayer?.cancel() } catch {}
    view.renderTask = null
    view.textLayer = null
  }

  disposeViewResources(view) {
    this.cancelTasks(view)
    if (view.canvas) {
      // Zero dimensions before detaching so WebKit releases the GPU backing store.
      view.canvas.width = 0
      view.canvas.height = 0
      view.canvas.remove()
      view.canvas = null
    }
    if (view.page) {
      try { view.page.cleanup() } catch {}
      view.page = null
    }
  }
}
