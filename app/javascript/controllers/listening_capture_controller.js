import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  static targets = ["trigger", "dialog", "content", "error", "status"]
  static values = { returnUrl: String }

  connect() {
    this.triggerTarget.disabled = false
  }

  open(event) {
    this.opener = event.currentTarget
    this.contentTarget.replaceChildren()
    this.dialogTarget.showModal()
    this.load(this.opener.dataset.url)
  }

  close() {
    if (!this.submitting) this.dialogTarget.close()
  }

  cancel(event) {
    if (this.submitting) event.preventDefault()
  }

  closed() {
    this.request?.abort()
    this.opener?.focus({ preventScroll: true })
  }

  choose(event) {
    this.load(event.currentTarget.dataset.url)
  }

  search(event) {
    event.preventDefault()
    const form = event.currentTarget
    const url = new URL(form.action)
    url.search = new URLSearchParams(new FormData(form))
    this.load(url)
  }

  async load(url) {
    this.request?.abort()
    const request = new AbortController()
    this.request = request
    this.errorTarget.hidden = true
    this.contentTarget.setAttribute("aria-busy", "true")
    try {
      const response = await fetch(url, { signal: request.signal, headers: { Accept: "text/html", "X-Requested-With": "XMLHttpRequest" } })
      if (!response.ok || response.redirected) throw new Error("Unable to open listening capture.")
      this.contentTarget.innerHTML = await response.text()
      this.setLocalDefaults()
      this.summarize()
      const heading = this.contentTarget.querySelector("h3") || this.dialogTarget.querySelector("h2")
      heading?.focus()
    } catch (error) {
      if (error.name !== "AbortError") this.showError(error.message)
    } finally {
      if (this.request === request) this.contentTarget.removeAttribute("aria-busy")
    }
  }

  setLocalDefaults() {
    const date = this.contentTarget.querySelector("[data-capture-date]")
    if (!date) return
    const now = new Date()
    const local = new Date(now.getTime() - now.getTimezoneOffset() * 60000).toISOString()
    date.value ||= local.slice(0, 10)
    const time = this.contentTarget.querySelector("[data-capture-time]")
    time.value ||= local.slice(11, 16)
    const zone = this.contentTarget.querySelector("[data-listening-capture-zone]")
    zone.value ||= Intl.DateTimeFormat().resolvedOptions().timeZone
  }

  tracks() {
    return Array.from(this.contentTarget.querySelectorAll("[data-capture-duration]"))
  }

  summarize() {
    const output = this.contentTarget.querySelector("[data-capture-summary]")
    if (!output) return
    const selected = this.tracks().filter(track => track.checked)
    const known = selected.length > 0 && selected.every(track => track.dataset.captureDuration !== "")
    const duration = selected.reduce((sum, track) => sum + Number(track.dataset.captureDuration), 0)
    output.textContent = `${selected.length} ${selected.length === 1 ? "recording" : "recordings"}${known ? ` · Approx. ${Math.max(1, Math.round(duration / 60000))} min` : ""}`
  }

  selectAll() {
    this.tracks().forEach(track => { track.checked = true })
    this.summarize()
  }

  selectSide(event) {
    const ids = event.currentTarget.dataset.sideSlots.split(",")
    this.tracks().forEach(track => { track.checked = ids.includes(track.value) })
    this.summarize()
  }

  layout(event) {
    this.contentTarget.querySelectorAll("[data-side-layout]").forEach(layout => {
      layout.hidden = layout.dataset.sideLayout !== event.currentTarget.value
    })
    this.selectAll()
  }

  moveEarlier(event) {
    const row = event.currentTarget.closest(".listening-capture-track")
    if (row.previousElementSibling?.classList.contains("listening-capture-track")) row.previousElementSibling.before(row)
    event.currentTarget.focus()
  }

  moveLater(event) {
    const row = event.currentTarget.closest(".listening-capture-track")
    row.nextElementSibling?.after(row)
    event.currentTarget.focus()
  }

  save(event) {
    event.preventDefault()
    const form = event.currentTarget
    const date = form.querySelector("[data-capture-date]").value
    const time = form.querySelector("[data-capture-time]").value
    form.elements["listening_capture[local_time]"].value = `${date}T${time}`
    this.submit(form)
  }

  reverse(event) {
    event.preventDefault()
    if (window.confirm("Reverse this listening capture?")) this.submit(event.currentTarget)
  }

  async submit(form) {
    if (this.submitting) return
    const data = new FormData(form)
    const buttons = this.contentTarget.querySelectorAll("[type=submit]")
    buttons.forEach(button => { button.disabled = true })
    this.submitting = true
    this.errorTarget.hidden = true
    try {
      const response = await fetch(form.action, { method: "POST", body: data, headers: { Accept: "application/json" } })
      if (response.status !== 204) {
        const error = await response.json().catch(() => ({}))
        throw new Error(error.error || "Listening could not be saved. Try again.")
      }
      this.dialogTarget.close()
      this.statusTarget.textContent = "Listening history updated."
      if (this.returnUrlValue) Turbo.visit(this.returnUrlValue)
      else await this.refresh()
    } catch (error) {
      this.showError(error.message)
    } finally {
      this.submitting = false
      buttons.forEach(button => { button.disabled = false })
    }
  }

  async refresh() {
    const response = await fetch(window.location.href, { headers: { Accept: "text/html", "X-Requested-With": "XMLHttpRequest" } })
      .catch(() => null)
    if (!response?.ok || response.redirected) return
    const page = new DOMParser().parseFromString(await response.text(), "text/html")
    const position = window.scrollY
    document.querySelectorAll("[data-listening-refresh][id]").forEach(section => {
      const updated = page.getElementById(section.id)
      if (updated) section.replaceWith(updated)
    })
    window.scrollTo({ top: position, behavior: "instant" })
  }

  showError(message) {
    this.errorTarget.textContent = message
    this.errorTarget.hidden = false
  }
}
