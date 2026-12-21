import { Turbo } from "@hotwired/turbo-rails"
import {
  collapseWhitespace,
  compactText,
  locateQuoteInPage,
  pageNumberOf,
  parseAnchorData
} from "utils/pdf_anchors"

export class PdfCommentReanchorer {
  constructor({ documentId, renderer, highlights, csrfToken, onAnchorApplied, onCommentRemoved }) {
    this.documentId = documentId
    this.renderer = renderer
    this.highlights = highlights
    this.csrfToken = csrfToken
    this.onAnchorApplied = onAnchorApplied
    this.onCommentRemoved = onCommentRemoved

    this.resolutionState = new Map()
    this.pageTextCache = new Map()
    this.inFlightSaves = new Set()
    this.aborted = false
    this.pendingRun = null
  }

  destroy() {
    this.aborted = true
    this.pageTextCache.clear()
  }

  isSettled(commentId) {
    const status = this.resolutionState.get(commentId)?.status
    return status === "resolved" || status === "failed" || status === "unmatched"
  }

  async resolvePending() {
    if (this.aborted || !this.renderer.pdfDocument) return
    if (this.pendingRun) return this.pendingRun

    this.pendingRun = (async () => {
      try {
        const pending = this.highlights.comments.filter(comment =>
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

          // Re-check after awaiting: a concurrent page render or reload may have settled this comment.
          if (this.isSettled(comment.id)) continue
          const current = this.highlights.findById(comment.id)
          if (!current || (current.rects || []).length > 0) continue

          if (candidate) {
            this.resolutionState.set(current.id, { status: "waiting-page", page: candidate.page })
            if (this.renderer.isPageRendered(candidate.page)) {
              await this.resolveOnPage(candidate.page)
            } else if (this.renderer.pageElement(candidate.page)) {
              this.renderer.renderPage(candidate.page)
            }
          } else if (parseAnchorData(current.anchor_data)?.reanchor_version_id) {
            this.resolutionState.set(current.id, { status: "failed" })
            await this.failReanchor(current)
          } else {
            this.resolutionState.set(current.id, { status: "unmatched" })
          }
        }
      } finally {
        this.pendingRun = null
        if (!this.hasUnsettledComments()) this.pageTextCache.clear()
      }
    })()

    return this.pendingRun
  }

  hasUnsettledComments() {
    return this.highlights.comments.some(comment =>
      (comment.rects || []).length === 0 &&
      collapseWhitespace(comment.selected_text) &&
      !this.isSettled(comment.id)
    )
  }

  async resolveOnPage(pageNumber) {
    if (this.aborted || !this.renderer.pdfDocument) return
    const pageEl = this.renderer.pageElement(pageNumber)
    if (!pageEl) return

    for (const comment of [...this.highlights.comments]) {
      if (this.aborted) return
      if ((comment.rects || []).length > 0) continue
      if (!collapseWhitespace(comment.selected_text)) continue
      if (this.isSettled(comment.id)) continue

      const state = this.resolutionState.get(comment.id)
      // Wait for findQuoteCandidate when searching so cross-page ambiguity checks aren't bypassed.
      if (state?.status === "searching") continue
      if (state?.status === "waiting-page" && state.page !== pageNumber) continue
      if (!state) {
        const preferred = pageNumberOf(comment.start_block_id)
        if (preferred && preferred !== pageNumber) continue
        if (!comment.prefix_text && !comment.postfix_text) continue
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

  async compactPageText(pageNumber) {
    if (this.pageTextCache.has(pageNumber)) return this.pageTextCache.get(pageNumber)

    const page = await this.renderer.pdfDocument.getPage(pageNumber)
    const content = await page.getTextContent()
    const text = compactText(content.items.map(item => item.str || "").join(""))
    if (!this.renderer.isPageRendered(pageNumber)) {
      try { page.cleanup() } catch {}
    }
    this.pageTextCache.set(pageNumber, text)
    return text
  }

  matchesOnText(text, page, target, prefix, postfix, limit) {
    const found = []
    let from = 0
    while (found.length < limit) {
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
      found.push({ page, score })
      from = position + 1
    }
    return found
  }

  async findQuoteCandidate(comment) {
    const target = compactText(comment.selected_text)
    if (!target) return null
    const prefix = compactText(comment.prefix_text)
    const postfix = compactText(comment.postfix_text)
    const preferredPage = pageNumberOf(comment.start_block_id)

    // Fast path: if the previous page still has a unique strong context match, avoid scanning the whole PDF.
    if (preferredPage && preferredPage >= 1 && preferredPage <= this.renderer.numPages && (prefix || postfix)) {
      const text = await this.compactPageText(preferredPage)
      if (this.aborted) return null
      const preferredMatches = this.matchesOnText(text, preferredPage, target, prefix, postfix, 20)
      const exactThreshold = (prefix ? 2 : 0) + (postfix ? 2 : 0)
      const strong = preferredMatches.filter(match => match.score >= exactThreshold)
      if (preferredMatches.length === 1 && strong.length === 1) {
        return { page: preferredPage }
      }
    }

    const matches = []
    for (let page = 1; page <= this.renderer.numPages; page++) {
      if (this.aborted) return null
      const text = await this.compactPageText(page)
      const pageMatches = this.matchesOnText(text, page, target, prefix, postfix, 20 - matches.length)
      matches.push(...pageMatches)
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

  async applyResolvedRects(comment, pageNumber, rects) {
    const previous = parseAnchorData(comment.anchor_data) || {}
    const nextAnchor = { ...previous, kind: "text", rects }
    delete nextAnchor.reanchor_version_id

    comment.rects = rects
    comment.anchor_data = nextAnchor
    comment.start_block_id = `page-${pageNumber}`
    comment.end_block_id = `page-${pageNumber}`
    this.resolutionState.set(comment.id, { status: "resolved" })
    this.highlights.rebuildIndexes()
    this.onAnchorApplied?.(pageNumber)

    const token = this.csrfToken()
    const payload = {
      anchor_data: JSON.stringify(nextAnchor),
      start_block_id: `page-${pageNumber}`,
      end_block_id: `page-${pageNumber}`
    }
    if (Number.isInteger(comment.start_offset)) payload.start_offset = comment.start_offset
    if (Number.isInteger(comment.end_offset)) payload.end_offset = comment.end_offset

    const savePromise = (async () => {
      try {
        const response = await fetch(`/documents/${this.documentId}/comments/${comment.id}/reanchor`, {
          method: "PATCH",
          headers: {
            "Content-Type": "application/json",
            "Accept": "application/json",
            ...(token ? { "X-CSRF-Token": token } : {})
          },
          body: JSON.stringify(payload)
        })
        if (!response.ok) {
          console.error("Failed to save rebuilt PDF anchor", response.status)
        }
      } catch (error) {
        console.error("Failed to save rebuilt PDF anchor", error)
      }
    })()

    this.inFlightSaves.add(savePromise)
    try {
      await savePromise
    } finally {
      this.inFlightSaves.delete(savePromise)
    }
  }

  async failReanchor(comment) {
    // Wait for concurrent anchor saves so the Turbo Stream payload reflects them.
    if (this.inFlightSaves.size > 0) await Promise.all([...this.inFlightSaves])
    if (this.aborted) return

    const token = this.csrfToken()
    try {
      const response = await fetch(`/documents/${this.documentId}/comments/${comment.id}/reanchor`, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          "Accept": "text/vnd.turbo-stream.html",
          ...(token ? { "X-CSRF-Token": token } : {})
        },
        body: JSON.stringify({ failed: true })
      })

      if (!response.ok) {
        console.error("Failed to move unmatched PDF comment to previous comments", response.status)
        this.resolutionState.delete(comment.id)
        return
      }

      const contentType = response.headers.get("Content-Type") || ""
      if (contentType.includes("turbo-stream")) {
        const html = await response.text()
        if (!this.aborted && html.trim()) {
          this.resolutionState.delete(comment.id)
          Turbo.renderStreamMessage(html)
          return
        }
      }
    } catch (error) {
      console.error("Failed to move unmatched PDF comment to previous comments", error)
      this.resolutionState.delete(comment.id)
      return
    }

    this.resolutionState.delete(comment.id)
    this.onCommentRemoved?.(comment.id)
  }
}
