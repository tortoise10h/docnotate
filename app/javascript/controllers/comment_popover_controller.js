import { Controller } from "@hotwired/stimulus"
import { flashCopiedButton, resetCopiedButton } from "utils/copy_feedback"

const REMOTE_EDGE_GAP = 24
const HIGHLIGHT_COLORS = ["green", "yellow", "blue", "red", "violet"]
const COLOR_CYCLE_DEBOUNCE_MS = 250

export default class extends Controller {
    static targets = [
        "source", "content", "popover", "popoverBody", "popoverFooter", "popoverColor", "popoverDate", "deleteForm",
        "copyButton",
        "colorCycleForm", "colorCycleInput",
        "popoverEditBody", "popoverEditText", "editForm", "editError", "editColor", "editColorOption"
    ]
    static values = { remote: Boolean }

    connect() {
	this.currentComment = null
	this.colorCycleTimer = null
	this.pendingColorCycle = null
	this.copyTimeout = null
	this.documentId = this.element.dataset.documentId
	this.boundKeydown = this.keydown.bind(this)
	document.addEventListener("keydown", this.boundKeydown)
    }

    disconnect() {
	this.flushPendingColorCycle()
	this.resetCopyState()
	document.removeEventListener("keydown", this.boundKeydown)
    }

    keydown(event) {
	if (!this.isOpen()) return

	if (event.key === "Escape") {
	    event.preventDefault()
	    if (this.isEditing()) {
		this.cancelEdit()
	    } else {
		this.hide()
	    }
	    return
	}

	const isMod = event.metaKey || event.ctrlKey
	if (isMod && event.shiftKey && event.key.toLowerCase() === "d") {
	    event.preventDefault()
	    this.deleteComment()
	    return
	}
    }

    isOpen() {
	return this.currentComment !== null && this.popoverTarget.style.display !== "none"
    }

    isEditing() {
	return this.hasPopoverEditBodyTarget && !this.popoverEditBodyTarget.hidden
    }

    deleteComment() {
	if (!this.currentComment) return
	this.clearPendingColorCycle()
	const submitButton = this.deleteFormTarget.querySelector('button[type="submit"]')
	if (submitButton) submitButton.click()
    }

    // A null rect means the anchor is unknown (remote nav) or off-screen (remote scroll)
    show(event) {
	const { comment, rect } = event.detail
	if (!comment) return

	if (this.pendingColorCycle && this.pendingColorCycle.commentId !== comment.id) {
	    this.flushPendingColorCycle()
	}

	this.currentComment = comment
	this.render(comment)
	if (rect) this.placeAt(rect)
    }

    placeAt(rect) {
	this.popoverTarget.style.display = "flex"
	this.position(rect)
    }

    reposition(event) {
	const { commentId, rect } = event.detail
	if (commentId !== this.currentComment?.id) return

	if (rect) {
	    this.placeAt(rect)
	} else {
	    this.popoverTarget.style.display = "none"
	}
    }

    render(comment) {
	this.resetCopyState()
	const color = comment.highlight_color || "green"
	this.updatePopoverColor(color)
	const hasContent = this.hasCopyableContent(comment)
	if (this.hasPopoverFooterTarget) this.popoverFooterTarget.hidden = !hasContent
	if (comment.content_html) {
	    // Server renders markdown but ships no wrapper; the class carries the
	    // markdown styling shared with the archived-comments view
	    this.popoverBodyTarget.innerHTML = `<div class="document__comment-markdown">${comment.content_html}</div>`
	} else if ((comment.content || "").trim()) {
	    this.popoverBodyTarget.textContent = comment.content
	} else {
	    this.popoverBodyTarget.innerHTML = `<p class="document__comment-popover-empty">Highlight (no comment)</p>`
	}
	this.popoverDateTarget.textContent = new Date(comment.created_at).toLocaleString()
	this.deleteFormTarget.action = this.commentEndpoint(comment)
	if (this.hasColorCycleFormTarget) this.colorCycleFormTarget.action = this.commentEndpoint(comment)
	if (this.hasColorCycleInputTarget) this.colorCycleInputTarget.value = color
	this.exitEditMode()
    }

    updatePopoverColor(color) {
	if (!this.hasPopoverColorTarget) return
	this.popoverColorTarget.className = `document__comment-popover-color document__comment-popover-color--${color}`
	this.popoverColorTarget.dataset.color = color
    }

    previousColor(event) {
	this.cycleColor(event, -1)
    }

    nextColor(event) {
	this.cycleColor(event, 1)
    }

    cycleColor(event, step) {
	if (event) {
	    event.preventDefault()
	    event.stopPropagation()
	}
	if (!this.currentComment || !this.hasColorCycleFormTarget || !this.hasColorCycleInputTarget) return

	const current = (this.isEditing() && this.hasEditColorTarget && this.editColorTarget.value) ||
	    this.currentComment.highlight_color ||
	    "green"
	const index = Math.max(0, HIGHLIGHT_COLORS.indexOf(current))
	const next = HIGHLIGHT_COLORS[(index + step + HIGHLIGHT_COLORS.length) % HIGHLIGHT_COLORS.length]
	const initialColor = this.pendingColorCycle?.commentId === this.currentComment.id
	    ? this.pendingColorCycle.initialColor
	    : (this.currentComment.highlight_color || "green")

	this.currentComment = { ...this.currentComment, highlight_color: next }
	this.updatePopoverColor(next)
	this.previewHighlightColor(this.currentComment.id, next)
	this.pendingColorCycle = { commentId: this.currentComment.id, color: next, initialColor }

	if (this.colorCycleTimer) {
	    clearTimeout(this.colorCycleTimer)
	    this.colorCycleTimer = null
	}

	if (this.isEditing()) {
	    this.setEditColor(next)
	    return
	}

	this.colorCycleTimer = setTimeout(() => this.flushPendingColorCycle(), COLOR_CYCLE_DEBOUNCE_MS)
    }

    previewHighlightColor(commentId, color) {
	if (this.remoteValue) {
	    this.dispatch("colorPreview", { detail: { commentId, color } })
	    return
	}

	this.element.querySelectorAll(`.document__comment-highlight[data-comment-id="${commentId}"]`).forEach(mark => {
	    HIGHLIGHT_COLORS.forEach(c => mark.classList.remove(`document__comment-highlight--${c}`))
	    mark.classList.add(`document__comment-highlight--${color}`)
	    mark.dataset.highlightColor = color
	})
    }

    flushPendingColorCycle() {
	if (this.colorCycleTimer) {
	    clearTimeout(this.colorCycleTimer)
	    this.colorCycleTimer = null
	}

	const pending = this.pendingColorCycle
	this.pendingColorCycle = null
	if (!pending || pending.color === pending.initialColor) return

	const endpoint = `/documents/${this.documentId}/comments/${pending.commentId}`
	if (this.hasColorCycleFormTarget && this.hasColorCycleInputTarget && this.colorCycleFormTarget.isConnected) {
	    this.colorCycleFormTarget.action = endpoint
	    this.colorCycleInputTarget.value = pending.color
	    this.colorCycleFormTarget.requestSubmit()
	    return
	}

	const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content
	fetch(endpoint, {
	    method: "PATCH",
	    headers: {
		"Content-Type": "application/x-www-form-urlencoded",
		"Accept": "text/vnd.turbo-stream.html",
		...(csrfToken ? { "X-CSRF-Token": csrfToken } : {})
	    },
	    body: new URLSearchParams({ highlight_color: pending.color }),
	    keepalive: true
	})
    }

    clearPendingColorCycle() {
	if (this.colorCycleTimer) {
	    clearTimeout(this.colorCycleTimer)
	    this.colorCycleTimer = null
	}
	this.pendingColorCycle = null
    }

    commentEndpoint(comment) {
	return `/documents/${this.documentId}/comments/${comment.id}`
    }

    position(markRect) {
	const contentRect = this.contentTarget.getBoundingClientRect()
	const containerRect = this.element.getBoundingClientRect()
	const left = this.remoteValue
	    ? contentRect.right - containerRect.left - this.popoverTarget.offsetWidth - REMOTE_EDGE_GAP
	    : Math.max(16, Math.min(markRect.right + 16, document.documentElement.clientWidth - this.popoverTarget.offsetWidth - 16)) - containerRect.left

	this.popoverTarget.style.left = `${left}px`
	const top = !this.remoteValue && left + containerRect.left < markRect.right
	    ? markRect.bottom + 8
	    : markRect.top
	this.popoverTarget.style.top = `${top - containerRect.top}px`
    }

    hasCopyableContent(comment = this.currentComment) {
	return (comment?.content || "").trim().length > 0
    }

    editComment() {
	if (!this.currentComment) return

	// Pause any pending quick-cycle timer so its reload won't kick the user out of edit mode
	if (this.colorCycleTimer) {
	    clearTimeout(this.colorCycleTimer)
	    this.colorCycleTimer = null
	}

	this.editFormTarget.action = this.commentEndpoint(this.currentComment)
	this.popoverBodyTarget.hidden = true
	if (this.hasPopoverFooterTarget) this.popoverFooterTarget.hidden = true
	this.popoverEditBodyTarget.hidden = false
	this.popoverEditTextTarget.value = this.currentComment.content || ""
	this.setEditColor(this.currentComment.highlight_color || "green")
	this.popoverEditTextTarget.focus()
	this.popoverEditTextTarget.dispatchEvent(new Event("input"))
    }

    selectEditColor(event) {
	event.preventDefault()
	event.stopPropagation()

	this.setEditColor(event.currentTarget.dataset.color || "green")
    }

    setEditColor(color) {
	if (this.hasEditColorTarget) this.editColorTarget.value = color
	this.editColorOptionTargets.forEach(option => {
	    const selected = option.dataset.color === color
	    option.classList.toggle("highlight-swatches__button--selected", selected)
	    option.setAttribute("aria-pressed", String(selected))
	})
    }

    cancelEdit() {
	this.exitEditMode()
	this.flushPendingColorCycle()
    }

    exitEditMode() {
	this.popoverBodyTarget.hidden = false
	if (this.hasPopoverFooterTarget) this.popoverFooterTarget.hidden = !this.hasCopyableContent()
	this.popoverEditBodyTarget.hidden = true
	this.popoverEditTextTarget.value = ""
	this.setEditColor("green")
	if (this.hasEditErrorTarget) this.editErrorTarget.textContent = ""
    }

    async copyComment(event) {
	if (event) {
	    event.preventDefault()
	    event.stopPropagation()
	}

	const content = this.currentComment?.content || ""
	if (!content.trim() || !this.hasCopyButtonTarget) return

	try {
	    await navigator.clipboard.writeText(content)
	    if (this.copyTimeout) clearTimeout(this.copyTimeout)
	    this.copyTimeout = flashCopiedButton(this.copyButtonTarget)
	} catch (error) {
	    console.error("Failed to copy comment:", error)
	}
    }

    resetCopyState() {
	if (this.copyTimeout) {
	    clearTimeout(this.copyTimeout)
	    this.copyTimeout = null
	}
	if (this.hasCopyButtonTarget) resetCopiedButton(this.copyButtonTarget)
    }

    hide() {
	this.flushPendingColorCycle()
	this.resetCopyState()
	this.exitEditMode()
	this.popoverTarget.style.display = "none"
	this.currentComment = null
	this.dispatch("closed")
    }

    reload() {
	const openCommentId = this.currentComment?.id
	if (openCommentId == null) return

	const comments = this.parseComments()
	const updated = comments.find(comment => comment.id === openCommentId)
	if (!updated) {
	    this.clearPendingColorCycle()
	    this.hide()
	    return
	}

	const hasPendingForOpen = this.pendingColorCycle?.commentId === updated.id
	const comment = hasPendingForOpen
	    ? { ...updated, highlight_color: this.pendingColorCycle.color }
	    : updated

	if (this.remoteValue) {
	    this.show({ detail: { comment } })
	    if (hasPendingForOpen) this.previewHighlightColor(comment.id, comment.highlight_color)
	    return
	}

	const newMark = this.findMarkForComment(comment.id)
	if (newMark) {
	    this.show({ detail: { comment, rect: newMark.getBoundingClientRect() } })
	    if (hasPendingForOpen) this.previewHighlightColor(comment.id, comment.highlight_color)
	}
    }

    parseComments() {
	try {
	    const parsed = JSON.parse(this.sourceTarget.textContent)
	    return Array.isArray(parsed) ? parsed : (parsed.current || [])
	} catch {
	    return []
	}
    }

    findMarkForComment(commentId) {
	return this.element.querySelector(`.document__comment-highlight[data-comment-id="${commentId}"]`)
    }
}
