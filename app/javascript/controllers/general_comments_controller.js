import { Controller } from "@hotwired/stimulus"
import { flashCopiedButton, resetCopiedButton } from "utils/copy_feedback"

export default class extends Controller {
    static targets = [
        "source", "toggle", "badge", "panel", "panelCount",
        "list", "item", "createForm", "createInput", "createError"
    ]

    connect() {
        this.copyTimeouts = new Map()
        this.boundKeydown = this.keydown.bind(this)
        document.addEventListener("keydown", this.boundKeydown)
        this.reloadFromSource()
    }

    disconnect() {
        this.resetAllCopyStates()
        document.removeEventListener("keydown", this.boundKeydown)
    }

    keydown(event) {
        if (!this.isOpen() || event.key !== "Escape") return

        event.preventDefault()
        const editing = this.editingItem()
        if (editing) {
            this.exitEditMode(editing)
            return
        }

        this.close()
    }

    isOpen() {
        return this.hasPanelTarget && !this.panelTarget.hidden
    }

    toggle() {
        if (this.isOpen()) {
            this.close()
        } else {
            this.open()
        }
    }

    open() {
        if (!this.hasPanelTarget) return

        this.panelTarget.hidden = false
        if (this.hasToggleTarget) {
            this.toggleTarget.setAttribute("aria-expanded", "true")
            this.toggleTarget.setAttribute("aria-pressed", "true")
        }

        if (this.hasCreateInputTarget && this.itemTargets.length === 0) {
            this.createInputTarget.focus()
        }
    }

    close() {
        if (!this.isOpen()) return

        this.cancelAllEdits()
        this.resetAllCopyStates()
        this.panelTarget.hidden = true
        if (this.hasToggleTarget) {
            this.toggleTarget.setAttribute("aria-expanded", "false")
            this.toggleTarget.setAttribute("aria-pressed", "false")
        }
    }

    async copyComment(event) {
        const button = event.currentTarget
        const commentId = button.dataset.commentId
        const comment = this.parseGeneralComments().find(entry => String(entry.id) === String(commentId))
        const content = comment?.content || ""
        if (!content.trim()) return

        try {
            await navigator.clipboard.writeText(content)
            const existingTimer = this.copyTimeouts.get(button)
            if (existingTimer) clearTimeout(existingTimer)
            this.copyTimeouts.set(button, flashCopiedButton(button))
        } catch (error) {
            console.error("Failed to copy comment:", error)
        }
    }

    resetAllCopyStates() {
        this.copyTimeouts.forEach((timer, button) => {
            clearTimeout(timer)
            resetCopiedButton(button)
        })
        this.copyTimeouts.clear()
    }

    editComment(event) {
        const item = this.findItem(event.currentTarget.dataset.commentId)
        if (!item) return

        this.cancelAllEdits()

        const body = item.querySelector('[data-role="body"]')
        const footer = item.querySelector('[data-role="footer"]')
        const editBody = item.querySelector('[data-role="edit-body"]')
        const input = item.querySelector('[data-role="edit-input"]')
        if (!body || !editBody || !input) return

        body.hidden = true
        if (footer) footer.hidden = true
        editBody.hidden = false
        input.value = input.dataset.originalContent ?? input.value
        input.focus()
        input.dispatchEvent(new Event("input"))
        item.scrollIntoView({ block: "nearest" })
    }

    cancelEdit(event) {
        const item = this.findItem(event.currentTarget.dataset.commentId)
        if (item) this.exitEditMode(item)
    }

    resetCreateForm() {
        if (this.hasCreateInputTarget) {
            this.createInputTarget.value = ""
            this.createInputTarget.dispatchEvent(new Event("input"))
        }
        if (this.hasCreateErrorTarget) {
            this.createErrorTarget.textContent = ""
        }
        if (this.hasListTarget) {
            this.listTarget.scrollTop = this.listTarget.scrollHeight
        }
    }

    reloadFromSource() {
        const count = this.parseGeneralComments().length
        if (this.hasBadgeTarget) {
            this.badgeTarget.textContent = count
            this.badgeTarget.hidden = count === 0
        }
        if (this.hasPanelCountTarget) {
            this.panelCountTarget.textContent = count
        }
    }

    parseGeneralComments() {
        if (!this.hasSourceTarget) return []

        try {
            const parsed = JSON.parse(this.sourceTarget.textContent)
            return Array.isArray(parsed.general) ? parsed.general : []
        } catch {
            return []
        }
    }

    findItem(commentId) {
        return this.itemTargets.find(item => item.dataset.commentId === String(commentId))
    }

    editingItem() {
        return this.itemTargets.find(item => {
            const editBody = item.querySelector('[data-role="edit-body"]')
            return editBody && !editBody.hidden
        })
    }

    cancelAllEdits() {
        this.itemTargets.forEach(item => this.exitEditMode(item))
    }

    exitEditMode(item) {
        const body = item.querySelector('[data-role="body"]')
        const footer = item.querySelector('[data-role="footer"]')
        const editBody = item.querySelector('[data-role="edit-body"]')
        const input = item.querySelector('[data-role="edit-input"]')
        const error = item.querySelector('[data-role="edit-error"]')

        if (body) body.hidden = false
        if (footer) footer.hidden = false
        if (editBody) editBody.hidden = true
        if (input && input.dataset.originalContent !== undefined) {
            input.value = input.dataset.originalContent
        }
        if (error) error.textContent = ""
    }
}
