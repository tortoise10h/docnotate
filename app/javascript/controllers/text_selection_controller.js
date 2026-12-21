import { Controller } from "@hotwired/stimulus"
import { install, uninstall } from "@github/hotkey"
import { BLOCK_SELECTOR } from "utils/dom_selectors"
import {
    blockIdOf,
    computeBlockOffsets,
    extractPostfix,
    extractPrefix,
    highlightRange,
    selectedLeafBlocks,
    unwrapHighlights
} from "utils/text_anchors"

const DEFAULT_HIGHLIGHT_COLOR = "green"
const HIGHLIGHT_COLORS = ["green", "yellow", "blue", "red", "violet"]

export default class extends Controller {
    static targets = ["button", "content", "form", "startBlockId", "endBlockId", "startOffset", "endOffset", "selectedText", "prefixText", "postfixText", "anchorData", "highlightColor", "colorOption", "commentInput", "commentText", "copyButton", "addNoteButton"]

    connect() {
        this.activeMarks = []
        this.hotkeyInstalled = false

        this.boundEvaluateSelection = this.evaluateSelection.bind(this)
        this.boundHandleMouseDown = this.handleMouseDown.bind(this)
        this.boundHandleOutsideClick = this.handleOutsideClick.bind(this)

        this.contentTarget.addEventListener("mouseup", this.boundEvaluateSelection)
        this.contentTarget.addEventListener("mousedown", this.boundHandleMouseDown)
        document.addEventListener("mousedown", this.boundHandleOutsideClick)
    }

    disconnect() {
        this.uninstallHotkey()
        this.contentTarget.removeEventListener("mouseup", this.boundEvaluateSelection)
        this.contentTarget.removeEventListener("mousedown", this.boundHandleMouseDown)
        document.removeEventListener("mousedown", this.boundHandleOutsideClick)
    }

    evaluateSelection() {
        const selection = window.getSelection()
        const selectedText = selection.toString().trim()

        // Always hide the button first if there's no actual text selected
        if (!selectedText) {
            this.hideButton()
            return
        }

        const range = selection.getRangeAt(0)

        // Collect all blocks intersected by the selection
        const blocks = selectedLeafBlocks(Array.from(this.contentTarget.querySelectorAll(BLOCK_SELECTOR)), range)
        if (blocks.length === 0) return

        const rects = range.getClientRects()
        if (rects.length === 0) return

        const prefixText = extractPrefix(range)
        const postfixText = extractPostfix(range)

        const { startOffset, endOffset } = computeBlockOffsets(range, blocks[0], blocks[blocks.length - 1])

        // One active highlight at a time: clear any prior mark before wrapping the new selection
        this.clearActiveHighlight()

        // Wrap the selected range in persistent <mark> elements and remove the native selection
        this.activeMarks = highlightRange(range, this.contentTarget)
        selection.removeAllRanges()

        const lastRect = rects[rects.length - 1] // Target the very last line segment of selection
        const containerRect = this.element.getBoundingClientRect()

        // Place button absolute to container at the exact end edge of selection
        const leftOffset = lastRect.right - containerRect.left
        const topOffset = lastRect.bottom - containerRect.top

        this.showButton(leftOffset, topOffset, blocks.map(blockIdOf), selectedText, prefixText, postfixText, startOffset, endOffset)
    }

    // The HTML viewer's bridge computes the anchor position in this container's coordinates
    showFromFrame({ detail }) {
        this.showButton(detail.left, detail.top, detail.blockIds, detail.selectedText, detail.prefixText, detail.postfixText, detail.startOffset, detail.endOffset, detail.anchorData)
    }

    moveFromFrame({ detail }) {
        this.buttonTarget.style.left = `${detail.left}px`
        this.buttonTarget.style.top = `${detail.top}px`
        this.commentInputTarget.style.left = `${detail.left}px`
        this.commentInputTarget.style.top = `${detail.top}px`
        if (this.buttonTarget.style.display !== "none") this.keepWithinViewport(this.buttonTarget)
        if (this.commentInputTarget.style.display !== "none") this.keepWithinViewport(this.commentInputTarget)
    }

    clearActiveHighlight() {
        unwrapHighlights(this.activeMarks, this.contentTarget)
        this.activeMarks = []
    }

    showButton(left, top, blockIds, text, prefixText, postfixText, startOffset, endOffset, anchorData = "") {
        this.buttonTarget.style.left = `${left}px`
        this.buttonTarget.style.top = `${top}px`
        this.buttonTarget.style.display = "inline-flex"
        this.commentInputTarget.style.display = "none"
        this.commentInputTarget.style.left = `${left}px`
        this.commentInputTarget.style.top = `${top}px`

        // Pass the selected text to the dedicated copy controller
        this.copyButtonTarget.dataset.selectionCopyTextValue = text

        // Populate hidden form fields for normal submission
        this.startBlockIdTarget.value = blockIds.length > 0 ? blockIds[0] : ""
        this.endBlockIdTarget.value = blockIds.length > 0 ? blockIds[blockIds.length - 1] : ""
        this.startOffsetTarget.value = startOffset
        this.endOffsetTarget.value = endOffset
        this.selectedTextTarget.value = text
        this.prefixTextTarget.value = prefixText
        this.postfixTextTarget.value = postfixText
        if (this.hasAnchorDataTarget) this.anchorDataTarget.value = anchorData || ""
        this.setColor(DEFAULT_HIGHLIGHT_COLOR)

        this.keepWithinViewport(this.buttonTarget)
        this.installHotkey()
    }

    selectColor(event) {
        event.preventDefault()
        event.stopPropagation()

        const color = event.currentTarget.dataset.color || DEFAULT_HIGHLIGHT_COLOR
        this.setColor(color)
    }

    highlightOnly(event) {
        event.preventDefault()
        event.stopPropagation()

        const color = event.currentTarget.dataset.color || DEFAULT_HIGHLIGHT_COLOR
        this.setColor(color)
        this.commentTextTarget.value = ""
        this.formTarget.requestSubmit()
    }

    setColor(color) {
        const normalized = HIGHLIGHT_COLORS.includes(color) ? color : DEFAULT_HIGHLIGHT_COLOR

        if (this.hasHighlightColorTarget) {
            this.highlightColorTarget.value = normalized
        }

        this.colorOptionTargets.forEach(option => {
            const selected = option.dataset.color === normalized
            option.classList.toggle("highlight-swatches__button--selected", selected)
            option.setAttribute("aria-pressed", String(selected))
        })

        this.activeMarks.forEach(mark => {
            HIGHLIGHT_COLORS.forEach(c => mark.classList.remove(`document__selection-highlight--${c}`))
            mark.classList.add(`document__selection-highlight--${normalized}`)
        })

        this.dispatch("colorChanged", { detail: { color: normalized } })
    }

    showCommentInput(event) {
        if (event) {
            event.preventDefault()
            event.stopPropagation()
        }

        this.uninstallHotkey()
        this.buttonTarget.style.display = "none"
        this.commentInputTarget.style.display = "flex"
        this.keepWithinViewport(this.commentInputTarget)
        this.commentTextTarget.focus()
    }

    installHotkey() {
        if (!this.hasButtonTarget || this.hotkeyInstalled) return

        this.buttonTarget.querySelectorAll("[data-hotkey]").forEach(element => install(element))
        this.hotkeyInstalled = true
    }

    uninstallHotkey() {
        if (!this.hasButtonTarget || !this.hotkeyInstalled) return

        this.buttonTarget.querySelectorAll("[data-hotkey]").forEach(element => uninstall(element))
        this.hotkeyInstalled = false
    }

    keepWithinViewport(element) {
        const containerRect = this.element.getBoundingClientRect()
        const rect = element.getBoundingClientRect()
        const viewportWidth = document.documentElement.clientWidth
        const viewportMax = viewportWidth - rect.width - 16
        const containerMax = containerRect.width >= rect.width + 24
            ? containerRect.right - rect.width - 12
            : viewportMax
        const maxLeft = Math.max(16, Math.min(viewportMax, containerMax))
        const left = Math.max(16, Math.min(rect.left, maxLeft))
        element.style.left = `${left - containerRect.left}px`
    }

    cancel() {
        this.hideButton()
    }

    hideButton() {
        this.uninstallHotkey()
        this.clearActiveHighlight()

        this.buttonTarget.style.display = "none"
        this.commentInputTarget.style.display = "none"
        this.commentTextTarget.value = ""
        this.startBlockIdTarget.value = ""
        this.endBlockIdTarget.value = ""
        this.startOffsetTarget.value = ""
        this.endOffsetTarget.value = ""
        this.selectedTextTarget.value = ""
        this.prefixTextTarget.value = ""
        this.postfixTextTarget.value = ""
        if (this.hasAnchorDataTarget) this.anchorDataTarget.value = ""
        this.copyButtonTarget.dataset.selectionCopyTextValue = ""
        this.setColor(DEFAULT_HIGHLIGHT_COLOR)

        // Lets the HTML viewer's bridge clear the selection marks inside the frame
        this.dispatch("hidden")
    }

    handleMouseDown() {
        this.clearActiveHighlight()
    }

    handleOutsideClick(event) {
        // Don't hide if the user is clicking the comment button or input area
        if (this.buttonTarget.contains(event.target)) return
        if (this.commentInputTarget.contains(event.target)) return

        this.hideButton()

        // Only clear the text selection when clicking outside the document paper
        if (!this.element.contains(event.target)) {
            window.getSelection().removeAllRanges()
        }
    }
}
