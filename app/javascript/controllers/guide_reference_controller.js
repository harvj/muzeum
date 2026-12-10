import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "body"]

  async open(event) {
    if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    event.preventDefault()
    if (!this.dialogTarget.open) {
      this.opener = event.currentTarget
      this.dialogTarget.showModal()
    }
    this.request?.abort()
    const request = new AbortController()
    this.request = request
    this.bodyTarget.setAttribute("aria-busy", "true")
    try {
      const response = await fetch(event.currentTarget.dataset.url, { signal: request.signal })
      if (!response.ok || response.redirected) throw new Error()
      const html = await response.text()
      if (request.signal.aborted) return
      this.bodyTarget.innerHTML = html
      this.dialogTarget.scrollTop = 0
      this.bodyTarget.querySelector("h3")?.focus({ preventScroll: true })
    } catch (error) {
      if (error.name === "AbortError") return
      this.bodyTarget.textContent = "This explanation could not load."
      this.bodyTarget.append(this.opener.cloneNode(true))
      this.bodyTarget.lastElementChild.removeAttribute("data-action")
    } finally {
      if (this.request === request) this.bodyTarget.removeAttribute("aria-busy")
    }
  }

  close() { this.dialogTarget.close() }

  preserveWhileOpen(event) {
    if (event.target === this.dialogTarget && this.dialogTarget.open) event.preventDefault()
  }

  closed() {
    if (this.dialogTarget.open) return

    this.request?.abort()
    this.bodyTarget.replaceChildren()
    this.opener?.focus({ preventScroll: true })
  }
}
