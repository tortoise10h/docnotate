const COPIED_CLASS = "document__comment-popover-copy--copied"
const ICON_HIDDEN_CLASS = "document__comment-copy-icon--hidden"

export function flashCopiedButton(button, { defaultLabel = "Copy comment", duration = 1800 } = {}) {
    if (!button) return null

    const defaultIcon = button.querySelector('[data-role="copy-default-icon"]')
    const successIcon = button.querySelector('[data-role="copy-success-icon"]')

    button.classList.add(COPIED_CLASS)
    if (defaultIcon && successIcon) {
        defaultIcon.classList.add(ICON_HIDDEN_CLASS)
        successIcon.classList.remove(ICON_HIDDEN_CLASS)
    }
    button.title = "Copied!"
    button.setAttribute("aria-label", "Copied!")

    return setTimeout(() => resetCopiedButton(button, { defaultLabel }), duration)
}

export function resetCopiedButton(button, { defaultLabel = "Copy comment" } = {}) {
    if (!button) return

    const defaultIcon = button.querySelector('[data-role="copy-default-icon"]')
    const successIcon = button.querySelector('[data-role="copy-success-icon"]')

    button.classList.remove(COPIED_CLASS)
    if (defaultIcon && successIcon) {
        defaultIcon.classList.remove(ICON_HIDDEN_CLASS)
        successIcon.classList.add(ICON_HIDDEN_CLASS)
    }
    button.title = defaultLabel
    button.setAttribute("aria-label", defaultLabel)
}
