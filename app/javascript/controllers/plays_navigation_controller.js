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
        Turbo.visit(location.href, { action: "replace" })
        return
      }
    }

    if (new URL(location.href).searchParams.has("restore")) {
      try {
        const saved = sessionStorage.getItem("muzeum:plays-scroll")
        if (saved !== null && Number.isFinite(Number(saved))) {
          sessionStorage.removeItem("muzeum:plays-scroll")
          requestAnimationFrame(() => window.scrollTo(0, Number(saved)))
        }
      } catch { /* Storage may be unavailable. */ }
    }
  }

  save(event) {
    if (!event.target.closest("a[data-plays-review]")) return
    try { sessionStorage.setItem("muzeum:plays-scroll", window.scrollY) } catch { /* Storage may be unavailable. */ }
  }
}
