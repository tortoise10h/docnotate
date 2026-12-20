import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
    static targets = ["link", "toggle", "panel", "list"]
    static values = { html: Boolean, pdf: Boolean }

    connect() {
        this.onKeydown = (event) => {
            if (event.key === "Escape") this.close()
        }

        if (this.pdfValue) {
            this.boundPdfOutline = (event) => this.renderPdfOutline(event.detail?.entries || [])
            this.boundPdfPage = (event) => this.updatePdfActive(event.detail?.page)
            document.addEventListener("pdf-viewer:outline", this.boundPdfOutline)
            document.addEventListener("pdf-viewer:pageChange", this.boundPdfPage)
            document.addEventListener("keydown", this.onKeydown)
            return
        }

        // HTML files keep their headings inside the frame; positions arrive via updateFromFrame
        if (this.htmlValue) {
            document.addEventListener("keydown", this.onKeydown)
            return
        }

        this.headings = this.linkTargets.flatMap(link => {
            const heading = document.getElementById(link.dataset.tableOfContentsHeadingId)
            return heading ? [{ link, heading }] : []
        })

        if (this.headings.length === 0) return

        this.observer = new IntersectionObserver(
            () => this.updateActiveLink(),
            { rootMargin: "-88px 0px 0px 0px", threshold: 0 }
        )
        this.headings.forEach(({ heading }) => this.observer.observe(heading))
        this.updateActiveLink()
        document.addEventListener("keydown", this.onKeydown)
    }

    disconnect() {
        this.observer?.disconnect()
        document.removeEventListener("keydown", this.onKeydown)
        if (this.boundPdfOutline) document.removeEventListener("pdf-viewer:outline", this.boundPdfOutline)
        if (this.boundPdfPage) document.removeEventListener("pdf-viewer:pageChange", this.boundPdfPage)
    }

    open() {
        this.panelTarget.hidden = false
        this.toggleTarget.hidden = true
        this.toggleTarget.setAttribute("aria-expanded", "true")

        if (this.activeLink) this.activeLink.scrollIntoView({ block: "nearest" })
    }

    close() {
        if (this.panelTarget.hidden) return

        this.panelTarget.hidden = true
        this.toggleTarget.hidden = false
        this.toggleTarget.setAttribute("aria-expanded", "false")
        this.toggleTarget.focus()
    }

    select(event) {
        event.preventDefault()

        if (this.pdfValue) {
            const page = Number(event.currentTarget.dataset.outlinePage)
            if (Number.isFinite(page)) this.dispatch("navigate", { detail: { page } })
            return
        }

        if (this.htmlValue) {
            this.dispatch("navigate", { detail: { blockId: event.currentTarget.dataset.tableOfContentsHeadingId } })
            return
        }

        const item = this.headings.find(({ link }) => link === event.currentTarget)
        if (!item) return

        this.dispatch("navigate", { detail: { blockId: item.heading.id } })
        item.heading.scrollIntoView({ behavior: "smooth", block: "start" })
    }

    updateFromFrame(event) {
        const { entries, threshold } = event.detail
        const linked = entries.flatMap(entry => {
            const link = this.linkTargets.find(target => target.dataset.tableOfContentsHeadingId === entry.blockId)
            return link ? [{ link, top: entry.top }] : []
        })
        if (linked.length === 0) return

        let activeItem = linked[0]
        linked.forEach(item => {
            if (item.top <= threshold) activeItem = item
        })

        this.setActiveLink(activeItem.link)
    }

    renderPdfOutline(entries) {
        if (!this.hasListTarget || entries.length === 0) return

        this.listTarget.replaceChildren()
        entries.forEach(entry => {
            const item = document.createElement("li")
            const link = document.createElement("a")
            link.href = `#pdf-page-${entry.page}`
            link.className = `document__toc-item document__toc-item--pdf document__toc-item--level-${Math.min(entry.level || 1, 4)}`
            link.dataset.action = "click->table-of-contents#select"
            link.dataset.outlinePage = String(entry.page)
            link.title = entry.title

            const title = document.createElement("span")
            title.className = "document__toc-title"
            title.textContent = entry.title

            const page = document.createElement("span")
            page.className = "document__toc-page"
            page.textContent = String(entry.page)

            link.append(title, page)
            item.append(link)
            this.listTarget.append(item)
        })
        this.toggleTarget.hidden = false
    }

    updatePdfActive(page) {
        if (!this.hasListTarget || !Number.isFinite(page)) return
        const links = Array.from(this.listTarget.querySelectorAll("[data-outline-page]"))
        let activeLink = null
        links.forEach(link => {
            if (Number(link.dataset.outlinePage) <= page) activeLink = link
        })
        links.forEach(link => {
            const isActive = link === activeLink
            link.classList.toggle("document__toc-item--active", isActive)
            if (isActive) {
                link.setAttribute("aria-current", "location")
            } else {
                link.removeAttribute("aria-current")
            }
        })
        if (activeLink && !this.panelTarget.hidden) activeLink.scrollIntoView({ block: "nearest" })
    }

    updateActiveLink() {
        const threshold = 88
        let activeHeading = this.headings[0]

        this.headings.forEach(item => {
            if (item.heading.getBoundingClientRect().top <= threshold) activeHeading = item
        })

        this.setActiveLink(activeHeading.link)
    }

    setActiveLink(activeLink) {
        this.activeLink = activeLink

        this.linkTargets.forEach(link => {
            const isActive = link === activeLink
            link.classList.toggle("document__toc-item--active", isActive)

            if (isActive) {
                link.setAttribute("aria-current", "location")
                if (!this.panelTarget.hidden) link.scrollIntoView({ block: "nearest" })
            } else {
                link.removeAttribute("aria-current")
            }
        })
    }
}
