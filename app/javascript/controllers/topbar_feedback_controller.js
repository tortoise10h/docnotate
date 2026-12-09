import { Controller } from "@hotwired/stimulus"

const TONES = ["success", "error", "neutral"]
const LEAVE_DURATION_MS = 180

export default class extends Controller {
    static targets = ["icon", "label"]
    static values = {
        duration: { type: Number, default: 1500 }
    }

    show(event) {
        const detail = event?.detail && typeof event.detail === "object" ? event.detail : {}
        const params = event?.params && typeof event.params === "object" ? event.params : {}
        const {
            icon = "check",
            label = "",
            tone = this.defaultToneFor(icon),
            duration = this.durationValue
        } = { ...params, ...detail }

        this.clearTimers()
        this.applyTone(tone)
        this.applyIcon(icon)
        this.labelTarget.textContent = label

        this.element.classList.remove("topbar-feedback--leaving")
        this.element.hidden = false
        this.restartEntranceAnimation()

        const visibleDuration = Number.isFinite(duration) && duration > 0 ? duration : this.durationValue
        this.hideTimeout = setTimeout(() => this.hide(), visibleDuration)
    }

    hide() {
        this.clearTimers()
        this.element.classList.add("topbar-feedback--leaving")
        this.leaveTimeout = setTimeout(() => {
            this.element.hidden = true
            this.element.classList.remove("topbar-feedback--leaving")
        }, LEAVE_DURATION_MS)
    }

    defaultToneFor(icon) {
        if (icon === "check") return "success"
        if (icon === "error") return "error"
        return "neutral"
    }

    applyTone(tone) {
        const activeTone = TONES.includes(tone) ? tone : "neutral"
        TONES.forEach(name => {
            this.element.classList.toggle(`topbar-feedback--${name}`, name === activeTone)
        })
    }

    applyIcon(icon) {
        this.iconTargets.forEach(el => {
            el.hidden = !icon || el.dataset.icon !== icon
        })
    }

    // Re-trigger the CSS entrance animation when consecutive events arrive while visible
    restartEntranceAnimation() {
        this.element.style.animation = "none"
        void this.element.offsetWidth
        this.element.style.animation = ""
    }

    clearTimers() {
        if (this.hideTimeout) {
            clearTimeout(this.hideTimeout)
            this.hideTimeout = null
        }
        if (this.leaveTimeout) {
            clearTimeout(this.leaveTimeout)
            this.leaveTimeout = null
        }
    }

    disconnect() {
        this.clearTimers()
    }
}
