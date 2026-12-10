import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  static targets = ["dialog", "body", "error", "status"]

  async open(event) {
    if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

    event.preventDefault()
    this.opener = event.currentTarget
    this.errorTarget.hidden = true
    this.dialogTarget.showModal()
    this.bodyTarget.setAttribute("aria-busy", "true")
    const request = new AbortController()
    this.request = request
    try {
      const response = await fetch(this.opener.href, {
        signal: request.signal, headers: { "X-Requested-With": "XMLHttpRequest" }
      })
      if (!response.ok || response.redirected) throw new Error()
      const html = await response.text()
      if (request.signal.aborted) return
      this.bodyTarget.innerHTML = html
      this.bodyTarget.querySelector("h3")?.focus({ preventScroll: true })
    } catch (error) {
      if (error.name !== "AbortError") this.showError("Musical identity could not load. Close the editor and try again.")
    } finally {
      if (this.request === request) this.bodyTarget.removeAttribute("aria-busy")
    }
  }

  async save(event) {
    if (!this.dialogTarget.open) return

    event.preventDefault()
    if (this.saving) return

    this.saving = true
    this.errorTarget.hidden = true
    try {
      const form = event.currentTarget
      const data = new FormData(form, event.submitter)
      const response = await fetch(form.action, { method: "POST", body: data, headers: { Accept: "application/json" } })
      if (response.status !== 204) {
        const payload = await response.json().catch(() => ({}))
        throw new Error(payload.error || "Musical identity could not be saved.")
      }
      this.dialogTarget.close()
      this.statusTarget.textContent = "Musical identity saved."
      Turbo.session.refresh(document.baseURI, { method: "morph", scroll: "preserve" })
    } catch (error) {
      this.showError(error.message)
    } finally {
      this.saving = false
    }
  }

  showError(text) {
    this.errorTarget.textContent = text
    this.errorTarget.hidden = false
  }

  dismissOutside(event) {
    const dialog = this.dialogTarget
    if (event.target !== dialog) return

    const { left, right, top, bottom } = dialog.getBoundingClientRect()
    if (event.clientX < left || event.clientX > right || event.clientY < top || event.clientY > bottom) this.close()
  }

  cancel(event) { if (this.saving) event.preventDefault() }

  close() { if (!this.saving) this.dialogTarget.close() }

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
