import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    resize() {
	const textarea = this.element
	textarea.style.height = "auto"
	const maxHeight = parseFloat(getComputedStyle(textarea).maxHeight)
	if (Number.isFinite(maxHeight) && textarea.scrollHeight > maxHeight) {
	    textarea.style.height = `${maxHeight}px`
	    textarea.style.overflowY = "auto"
	} else {
	    textarea.style.height = `${textarea.scrollHeight}px`
	    textarea.style.overflowY = "hidden"
	}
    }
}
