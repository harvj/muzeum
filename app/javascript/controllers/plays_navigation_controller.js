import { Controller } from "@hotwired/stimulus"
import { Turbo } from "@hotwired/turbo-rails"

export default class extends Controller {
  connect() {
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    const cookie = `plays_time_zone=${encodeURIComponent(zone)}`
    const stored = document.cookie.split("; ")
    if (zone && !stored.includes(cookie) && !stored.includes(`plays_time_zone=${zone}`)) {
      document.cookie = `${cookie}; Path=/; SameSite=Lax; Max-Age=31536000${location.protocol === "https:" ? "; Secure" : ""}`
      if (!["UTC", "Etc/UTC"].includes(zone) && document.cookie.split("; ").includes(cookie)) {
        this.refreshForZone()
        return
      }
    }

    if (new URL(location.href).searchParams.has("restore")) this.restore()
  }

  async refreshForZone() {
    const url = this.element.dataset.dashboardSyncUrlValue
    if (!url) return
    try {
      const response = await fetch(url, { headers: { Accept: "text/vnd.turbo-stream.html" } })
      if (response.ok && !response.redirected && this.element.isConnected) {
        Turbo.renderStreamMessage(await response.text())
      }
    } catch { /* The existing archive remains usable. */ }
  }

  restore() {
    try {
      const saved = JSON.parse(sessionStorage.getItem("muzeum:plays-scroll"))
      if (!saved) return
      sessionStorage.removeItem("muzeum:plays-scroll")
      if (Number.isFinite(saved)) {
        requestAnimationFrame(() => window.scrollTo(0, saved))
        return
      }
      if (!Array.isArray(saved.anchors)) return
      requestAnimationFrame(() => {
        for (const { id, top } of saved.anchors) {
          const row = document.getElementById(id)
          if (row) {
            window.scrollBy(0, row.getBoundingClientRect().top - top)
            return
          }
        }
        const first = this.element.querySelector(".play-row")
        const top = first ? window.scrollY + first.getBoundingClientRect().top : 0
        const headerBottom = document.querySelector("header")?.getBoundingClientRect().bottom || 0
        window.scrollTo(0, Math.min(saved.y, Math.max(0, top - Math.max(0, headerBottom))))
      })
    } catch { /* Storage may be unavailable. */ }
  }

  save(event) {
    const link = event.target.closest("a[data-plays-review]")
    if (!link) return
    const rows = [...this.element.querySelectorAll(".play-row")]
    const pivot = rows.findIndex(row => row.getBoundingClientRect().bottom > 0)
    const index = Math.max(pivot, 0)
    const anchors = [...rows.slice(index), ...rows.slice(0, index).reverse()]
      .map(row => ({ id: row.id, top: row.getBoundingClientRect().top }))
    try {
      sessionStorage.setItem("muzeum:plays-scroll", JSON.stringify({
        anchors, y: window.scrollY
      }))
    } catch { /* Storage may be unavailable. */ }
  }
}
