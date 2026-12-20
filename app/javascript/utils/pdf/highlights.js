import {
  PDF_HIGHLIGHT_COLORS,
  anchorRects,
  findCommentAtPoint,
  highlightColorFor,
  parseAnchorData,
  readingOrder
} from "utils/pdf_anchors"

const DEFAULT_COLOR = "green"

export class PdfHighlightLayer {
  constructor() {
    this.comments = []
    this.commentsById = new Map()
    this.commentsByPage = new Map()
    this.paintedPages = new Set()
    this.activeId = null
    this.focusedCommentId = null
    this.pendingSelection = null
    this.pendingSelectionColor = DEFAULT_COLOR
  }

  loadFromPayload(sourceEl) {
    this.comments = []
    this.commentsById.clear()
    this.commentsByPage.clear()
    if (!sourceEl) return

    try {
      const parsed = JSON.parse(sourceEl.textContent)
      const current = Array.isArray(parsed) ? parsed : (parsed.current || [])
      this.comments = current
        .filter(comment => comment && comment.start_block_id)
        .map(comment => {
          const anchorData = parseAnchorData(comment.anchor_data)
          return { ...comment, anchor_data: anchorData, rects: anchorRects({ anchor_data: anchorData }) }
        })
      this.rebuildIndexes()
    } catch {
      this.comments = []
    }
  }

  rebuildIndexes() {
    this.commentsById.clear()
    this.commentsByPage.clear()

    for (const comment of this.comments) {
      this.commentsById.set(comment.id, comment)
      const pages = new Set()
      for (const rect of (comment.rects || [])) {
        pages.add(rect.page)
      }
      for (const page of pages) {
        if (!this.commentsByPage.has(page)) this.commentsByPage.set(page, [])
        this.commentsByPage.get(page).push(comment)
      }
    }
  }

  commentPages(comment) {
    if (!comment?.rects?.length) return []
    return Array.from(new Set(comment.rects.map(rect => rect.page)))
  }

  pendingSelectionPages() {
    if (!this.pendingSelection?.rects?.length) return []
    return Array.from(new Set(this.pendingSelection.rects.map(rect => rect.page)))
  }

  hasCommentsOnPage(pageNumber) {
    const list = this.commentsByPage.get(pageNumber)
    return Boolean(list && list.length > 0)
  }

  placeableComments() {
    return this.comments.filter(comment => (comment.rects || []).length > 0)
  }

  orderedMarkedIds() {
    return readingOrder(this.placeableComments()).map(comment => comment.id)
  }

  findById(commentId) {
    return this.commentsById.get(commentId) || null
  }

  findAtPoint(pageNumber, x, y) {
    const candidates = this.commentsByPage.get(pageNumber)
    if (!candidates || candidates.length === 0) return null
    return findCommentAtPoint(candidates, pageNumber, x, y)
  }

  setPendingSelection(selection) {
    const affected = new Set(this.pendingSelectionPages())
    this.pendingSelection = selection
    this.pendingSelectionColor = DEFAULT_COLOR
    for (const page of this.pendingSelectionPages()) affected.add(page)
    return affected
  }

  setPendingSelectionColor(color) {
    if (!PDF_HIGHLIGHT_COLORS.includes(color) || !this.pendingSelection) return new Set()
    this.pendingSelectionColor = color
    return new Set(this.pendingSelectionPages())
  }

  clearPendingSelection() {
    const affected = new Set(this.pendingSelectionPages())
    this.pendingSelection = null
    this.pendingSelectionColor = DEFAULT_COLOR
    return affected
  }

  setActive(commentId) {
    const affected = new Set()
    if (this.activeId != null) {
      for (const page of this.commentPages(this.findById(this.activeId))) affected.add(page)
    }
    this.activeId = commentId
    this.focusedCommentId = commentId
    if (commentId != null) {
      for (const page of this.commentPages(this.findById(commentId))) affected.add(page)
    }
    return affected
  }

  clearActive() {
    return this.setActive(null)
  }

  previewColor(commentId, color) {
    if (!Number.isInteger(commentId) || !PDF_HIGHLIGHT_COLORS.includes(color)) return new Set()
    const comment = this.findById(commentId)
    if (!comment) return new Set()
    comment.highlight_color = color
    return new Set(this.commentPages(comment))
  }

  renderPage(pageEl, pageNumber) {
    if (!pageEl) return
    const overlay = pageEl.querySelector(".pdf-viewer__highlight-layer")
    if (!overlay) return

    const pageComments = this.commentsByPage.get(pageNumber) || []
    const selectionRects = (this.pendingSelection?.rects || []).filter(rect => rect.page === pageNumber)

    if (pageComments.length === 0 && selectionRects.length === 0) {
      if (this.paintedPages.has(pageNumber)) {
        overlay.replaceChildren()
        this.paintedPages.delete(pageNumber)
      }
      return
    }

    const fragment = document.createDocumentFragment()
    for (const comment of pageComments) {
      const color = highlightColorFor(comment)
      for (const rect of comment.rects) {
        if (rect.page !== pageNumber) continue
        fragment.append(this.highlightRectElement(rect, comment, color))
      }
    }
    for (const rect of selectionRects) {
      fragment.append(this.selectionRectElement(rect, this.pendingSelectionColor))
    }

    overlay.replaceChildren(fragment)
    this.paintedPages.add(pageNumber)
  }

  renderPages(pageElements, pageNumbers) {
    for (const num of pageNumbers) {
      this.renderPage(pageElements.get(num), num)
    }
  }

  renderDirtyPages(pageElements) {
    const pages = new Set([
      ...this.paintedPages,
      ...this.commentsByPage.keys(),
      ...this.pendingSelectionPages()
    ])
    this.renderPages(pageElements, pages)
  }

  viewportRectFor(pageEl, rect) {
    if (!pageEl || !rect) return null
    const box = pageEl.getBoundingClientRect()
    return {
      left: box.left + rect.x * box.width,
      top: box.top + rect.y * box.height,
      right: box.left + (rect.x + rect.w) * box.width,
      bottom: box.top + (rect.y + rect.h) * box.height
    }
  }

  visibleRectForFocused(pageElements) {
    if (this.focusedCommentId == null) return { commentId: null, rect: null }
    const comment = this.findById(this.focusedCommentId)
    if (!comment) return { commentId: this.focusedCommentId, rect: null }

    for (const rect of (comment.rects || [])) {
      const viewport = this.viewportRectFor(pageElements.get(rect.page), rect)
      if (viewport && viewport.bottom > 0 && viewport.top < window.innerHeight) {
        return { commentId: this.focusedCommentId, rect: viewport }
      }
    }
    return { commentId: this.focusedCommentId, rect: null }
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
}
