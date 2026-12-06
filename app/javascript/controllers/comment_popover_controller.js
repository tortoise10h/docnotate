import { Controller } from "@hotwired/stimulus"

const REMOTE_EDGE_GAP = 24
const HIGHLIGHT_COLORS = ["green", "yellow", "blue", "red", "violet"]

export default class extends Controller {
    static targets = [
        "source", "content", "popover", "popoverBody", "popoverColor", "popoverDate", "deleteForm",
        "colorCycleForm", "colorCycleInput",
        "popoverEditBody", "popoverEditText", "editForm", "editError", "editColor", "editColorOption"
    ]
    static values = { remote: Boolean }

    connect() {
	this.currentComment = null
	this.documentId = this.element.dataset.documentId
	this.boundKeydown = this.keydown.bind(this)
	document.addEventListener("keydown", this.boundKeydown)
    }

    disconnect() {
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
	const submitButton = this.deleteFormTarget.querySelector('button[type="submit"]')
	if (submitButton) submitButton.click()
    }

    // A null rect means the anchor is unknown (remote nav) or off-screen (remote scroll)
    show(event) {
	const { comment, rect } = event.detail
	if (!comment) return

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
	const color = comment.highlight_color || "green"
	this.updatePopoverColor(color)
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

	const current = this.currentComment.highlight_color || "green"
	const index = Math.max(0, HIGHLIGHT_COLORS.indexOf(current))
	const next = HIGHLIGHT_COLORS[(index + step + HIGHLIGHT_COLORS.length) % HIGHLIGHT_COLORS.length]

	this.currentComment = { ...this.currentComment, highlight_color: next }
	this.updatePopoverColor(next)
	this.colorCycleFormTarget.action = this.commentEndpoint(this.currentComment)
	this.colorCycleInputTarget.value = next
	this.colorCycleFormTarget.requestSubmit()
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

    editComment() {
	if (!this.currentComment) return

	this.editFormTarget.action = this.commentEndpoint(this.currentComment)
	this.popoverBodyTarget.hidden = true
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
    }

    exitEditMode() {
	this.popoverBodyTarget.hidden = false
	this.popoverEditBodyTarget.hidden = true
	this.popoverEditTextTarget.value = ""
	this.setEditColor("green")
	if (this.hasEditErrorTarget) this.editErrorTarget.textContent = ""
    }

    hide() {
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
	    this.hide()
	    return
	}

	if (this.remoteValue) {
	    this.show({ detail: { comment: updated } })
	    return
	}

	const newMark = this.findMarkForComment(updated.id)
	if (newMark) this.show({ detail: { comment: updated, rect: newMark.getBoundingClientRect() } })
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
