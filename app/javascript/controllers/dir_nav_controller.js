import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["input", "dropdown"]
  static values = {
    entries: { type: Array, default: [] },
    frameId: { type: String, default: "filesystem_tree" }
  }

  connect() {
    this.selectedIndex = -1
    this.filteredEntries = []
    this.boundClickOutside = this.clickOutside.bind(this)
    document.addEventListener("click", this.boundClickOutside)

    const frame = this.frameElement
    if (frame && frame.dataset.dirNavRefocus === "true") {
      delete frame.dataset.dirNavRefocus
      requestAnimationFrame(() => {
        if (this.hasInputTarget) this.inputTarget.focus()
      })
    }
  }

  disconnect() {
    document.removeEventListener("click", this.boundClickOutside)
  }

  get frameElement() {
    return document.getElementById(this.frameIdValue) || this.element.closest("turbo-frame")
  }

  get isOpen() {
    return this.hasDropdownTarget && !this.dropdownTarget.hidden
  }

  get optionElements() {
    if (!this.hasDropdownTarget) return []
    return Array.from(this.dropdownTarget.querySelectorAll("[role='option']"))
  }

  filter() {
    const query = this.inputTarget.value.trim()
    if (!query) {
      this.closeDropdown()
      return
    }

    const lowerQuery = query.toLowerCase()
    const matches = this.entriesValue.filter((entry) =>
      entry.name.toLowerCase().includes(lowerQuery)
    )

    // Prioritize prefix matches while preserving directory-first order within each group
    matches.sort((a, b) => {
      const aPrefix = a.name.toLowerCase().startsWith(lowerQuery) ? 0 : 1
      const bPrefix = b.name.toLowerCase().startsWith(lowerQuery) ? 0 : 1
      if (aPrefix !== bPrefix) return aPrefix - bPrefix
      return 0
    })

    this.filteredEntries = matches
    this.renderDropdown(matches, query)
  }

  keydown(event) {
    if (event.key === "Escape") {
      if (this.isOpen) {
        event.preventDefault()
        event.stopPropagation()
        this.closeDropdown()
      } else if (this.inputTarget.value.length > 0) {
        event.preventDefault()
        event.stopPropagation()
        this.inputTarget.value = ""
      }
      return
    }

    if (!this.isOpen) return

    if (event.key === "ArrowDown") {
      event.preventDefault()
      this.moveSelection(1)
    } else if (event.key === "ArrowUp") {
      event.preventDefault()
      this.moveSelection(-1)
    } else if (event.key === "Enter" && !event.isComposing) {
      event.preventDefault()
      this.confirmSelected()
    }
  }

  selectFromHover(event) {
    const index = Number(event.currentTarget.dataset.dirNavIndex)
    if (Number.isInteger(index)) {
      this.setSelectedIndex(index, { scroll: false })
    }
  }

  preventBlur(event) {
    event.preventDefault()
  }

  choose(event) {
    event.preventDefault()
    const index = Number(event.currentTarget.dataset.dirNavIndex)
    if (!Number.isInteger(index)) return

    const entry = this.filteredEntries[index]
    if (entry) this.activateEntry(entry)
  }

  clickOutside(event) {
    if (!this.element.contains(event.target)) {
      this.closeDropdown()
    }
  }

  renderDropdown(matches, query) {
    this.dropdownTarget.textContent = ""

    if (matches.length === 0) {
      const empty = document.createElement("li")
      empty.className = "file-tree__nav-empty"
      empty.textContent = `No matches for "${query}"`
      this.dropdownTarget.appendChild(empty)
      this.dropdownTarget.hidden = false
      this.inputTarget.setAttribute("aria-expanded", "true")
      this.selectedIndex = -1
      this.inputTarget.removeAttribute("aria-activedescendant")
      return
    }

    const fragment = document.createDocumentFragment()
    matches.forEach((entry, index) => {
      fragment.appendChild(this.buildOption(entry, index))
    })

    this.dropdownTarget.appendChild(fragment)
    this.dropdownTarget.hidden = false
    this.inputTarget.setAttribute("aria-expanded", "true")
    this.setSelectedIndex(0, { scroll: false })
  }

  buildOption(entry, index) {
    const li = document.createElement("li")
    li.setAttribute("role", "none")

    const button = document.createElement("button")
    button.type = "button"
    button.id = `${this.frameIdValue}_nav_option_${index}`
    button.className = "file-tree__nav-option"
    if (!entry.is_directory && !entry.supported) {
      button.classList.add("file-tree__nav-option--disabled")
      button.setAttribute("aria-disabled", "true")
    }
    button.setAttribute("role", "option")
    button.setAttribute("aria-selected", "false")
    button.dataset.dirNavIndex = String(index)
    button.dataset.action = "mousedown->dir-nav#preventBlur mouseenter->dir-nav#selectFromHover click->dir-nav#choose"

    const icon = document.createElement("span")
    icon.className = `file-tree__nav-icon ${entry.is_directory ? "file-tree__nav-icon--folder" : "file-tree__nav-icon--file"}`
    icon.textContent = entry.is_directory ? "▸" : "•"

    const name = document.createElement("span")
    name.className = "file-tree__nav-name"
    name.textContent = entry.name

    button.append(icon, name)

    if (entry.is_directory) {
      const hint = document.createElement("span")
      hint.className = "file-tree__nav-badge"
      hint.textContent = "dir"
      button.appendChild(hint)
    } else if (entry.supported && entry.file_type) {
      const badge = document.createElement("span")
      badge.className = "file-tree__nav-badge"
      badge.textContent = entry.file_type === "markdown" ? "md" : entry.file_type
      button.appendChild(badge)
    }

    li.appendChild(button)
    return li
  }

  moveSelection(delta) {
    const options = this.optionElements
    if (options.length === 0) return

    const base = this.selectedIndex < 0 ? 0 : this.selectedIndex
    const nextIndex = (base + delta + options.length) % options.length
    this.setSelectedIndex(nextIndex, { scroll: true })
  }

  setSelectedIndex(index, { scroll }) {
    const options = this.optionElements
    if (options.length === 0 || index < 0 || index >= options.length) {
      this.selectedIndex = -1
      this.inputTarget.removeAttribute("aria-activedescendant")
      return
    }

    this.selectedIndex = index
    options.forEach((option, i) => {
      const selected = i === index
      option.classList.toggle("file-tree__nav-option--active", selected)
      option.setAttribute("aria-selected", String(selected))
    })

    const active = options[index]
    this.inputTarget.setAttribute("aria-activedescendant", active.id)
    if (scroll) active.scrollIntoView({ block: "nearest" })
  }

  confirmSelected() {
    if (this.selectedIndex < 0 || this.selectedIndex >= this.filteredEntries.length) return

    const entry = this.filteredEntries[this.selectedIndex]
    if (entry) this.activateEntry(entry)
  }

  activateEntry(entry) {
    if (!entry.url) return

    if (entry.is_directory) {
      const frame = this.frameElement
      this.inputTarget.value = ""
      this.closeDropdown()
      if (frame) {
        frame.dataset.dirNavRefocus = "true"
        frame.src = entry.url
      }
      return
    }

    if (entry.supported) {
      this.closeDropdown()
      if (window.Turbo) {
        window.Turbo.visit(entry.url)
      } else {
        window.location.assign(entry.url)
      }
    }
  }

  closeDropdown() {
    if (!this.hasDropdownTarget) return
    this.dropdownTarget.hidden = true
    this.dropdownTarget.textContent = ""
    this.filteredEntries = []
    this.selectedIndex = -1
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
  }
}
