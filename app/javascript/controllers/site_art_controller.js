import { Controller } from "@hotwired/stimulus"
import { artworkTreatment, readingSurface } from "site_art_presentation"

const refreshInterval = 60000
const imageTimeout = 5000

export default class extends Controller {
  static values = { urls: Object }

  connect() {
    this.background = this.element.querySelector(".site-art-background")
    this.snapshot ??= this.urlsValue
    this.refreshRegions()
    this.refreshTimer = setInterval(() => this.refreshSnapshot(), refreshInterval)
    this.scheme = matchMedia("(prefers-color-scheme: dark)")
    this.updateBackground = () => this.showBackground()
    this.scheme.addEventListener("change", this.updateBackground)
    this.appearance = new MutationObserver(this.updateBackground)
    this.appearance.observe(document.documentElement, {
      attributes: true, attributeFilter: ["data-appearance-preference"]
    })
    this.clearIcon = () => {
      this.iconLoad?.abort()
      this.icon?.remove()
    }
    this.render = () => {
      this.refreshRegions()
      this.showBackground()
    }
    document.addEventListener("turbo:render", this.render)
    document.addEventListener("turbo:before-render", this.clearIcon)
    this.showBackground()
    if (!this.snapshot.release) this.refreshSnapshot()
    this.showIcon()
  }

  disconnect() {
    clearInterval(this.refreshTimer)
    this.snapshotLoad?.abort()
    this.snapshotLoad = undefined
    this.backgroundKey = undefined
    this.iconURL = undefined
    this.scheme.removeEventListener("change", this.updateBackground)
    this.appearance.disconnect()
    document.removeEventListener("turbo:render", this.render)
    document.removeEventListener("turbo:before-render", this.clearIcon)
    this.clearIcon()
    this.backgroundLoad?.abort()
  }

  refreshRegions() {
    this.regions = {
      top: document.querySelector("body > header"),
      default: document.querySelector("body > main"),
      bottom: document.querySelector("body > footer")
    }
    this.themeControl = document.querySelector("body > .shell-appearance")
    this.applyTreatment(this.background ? this.appliedRecord : undefined)
  }

  async refreshSnapshot() {
    if (document.hidden || this.snapshotLoad) return
    const load = this.snapshotLoad = new AbortController()
    const timeout = setTimeout(() => load.abort(), imageTimeout)
    try {
      const response = await fetch("/site-art", {
        credentials: "omit", redirect: "error", signal: load.signal
      })
      if (!response.ok) return
      const snapshot = await response.json()
      if (load.signal.aborted || !/^[a-f0-9]{64}$/.test(snapshot?.release ?? "")) return
      this.snapshot = snapshot
      this.showBackground()
      this.showIcon()
    } catch (_) {
      // Preserve the current image and treatment when refresh fails.
    } finally {
      clearTimeout(timeout)
      if (this.snapshotLoad === load) this.snapshotLoad = undefined
    }
  }

  clearBackground() {
    this.background?.remove()
    this.background = undefined
    this.appliedRecord = undefined
    this.applyTreatment()
  }

  applyTreatment(record) {
    for (const [region, element] of Object.entries(this.regions)) {
      if (!element) continue
      const values = record ? artworkTreatment(record, region) : {}
      for (const name of ["foreground", "text-shadow", "backing"]) {
        const property = `--art-${name}`
        if (values[name]) element.style.setProperty(property, values[name])
        else element.style.removeProperty(property)
      }
      if (region === "default" && values.foreground) element.style.setProperty("--reading-surface", readingSurface(values.foreground))
      else element.style.removeProperty("--reading-surface")
      element.toggleAttribute("data-art-treatment", Object.values(values).some(Boolean))
    }
  }

  async showBackground() {
    const root = document.documentElement
    const variants = ["light", "dark"].filter(mode => {
      const variant = this.snapshot[mode]
      return variant?.url && Object.keys(this.regions).every(role => artworkTreatment(variant, role).foreground)
    })
    const paired = variants.length === 2 && this.snapshot.light.url !== this.snapshot.dark.url
    if (this.themeControl) {
      this.themeControl.hidden = !paired
      if (!paired) this.themeControl.open = false
    }
    const preference = root.dataset.appearancePreference
    const system = this.scheme.matches ? "dark" : "light"
    const theme = paired ? (variants.includes(preference) ? preference : system) : variants[0]
    const record = theme ? this.snapshot[theme] : (this.snapshot[system] || this.snapshot[system === "dark" ? "light" : "dark"])
    const appearance = theme && (!paired || preference !== "system") ? theme : "system"
    const key = JSON.stringify([theme, appearance, this.snapshot.release, record])
    if (key === this.backgroundKey) return

    this.backgroundKey = key
    this.backgroundLoad?.abort()
    if (this.background && this.background.getAttribute("src") === record?.url) {
      this.appliedRecord = record
      this.applyTreatment(record)
      root.dataset.appearance = appearance
      return
    }

    if (!record) {
      root.dataset.appearance = "system"
      this.clearBackground()
      return
    }

    const load = this.backgroundLoad = new AbortController()
    const image = await this.decode(record.url, load.signal)
    if (load.signal.aborted) return

    if (!image) {
      this.clearBackground()
      root.dataset.appearance = "system"
      this.backgroundKey = undefined
      return
    }

    this.clearBackground()
    root.dataset.appearance = appearance

    image.className = "site-art-background"
    image.alt = ""
    image.addEventListener("error", () => {
      if (this.background === image) {
        this.backgroundKey = undefined
        this.clearBackground()
      }
    }, { once: true })
    this.appliedRecord = record
    this.background = image
    this.element.prepend(image)
    this.applyTreatment(record)
  }

  async showIcon() {
    const url = this.snapshot.favicon
    if (url === this.iconURL) return

    this.iconURL = url
    this.clearIcon()
    const load = this.iconLoad = new AbortController()
    const image = await this.decode(url, load.signal)
    if (!image || load.signal.aborted) return

    const icon = this.icon = document.createElement("link")
    icon.rel = "icon"
    icon.crossOrigin = "anonymous"
    icon.referrerPolicy = "no-referrer"
    if (url.endsWith(".svg")) icon.sizes = "any"
    icon.href = url
    icon.addEventListener("error", this.clearIcon, { once: true })
    document.head.append(icon)
  }

  async decode(url, signal) {
    if (!url) return

    const image = new Image()
    image.crossOrigin = "anonymous"
    image.referrerPolicy = "no-referrer"
    image.fetchPriority = "low"
    const cancel = () => image.removeAttribute("src")
    signal.addEventListener("abort", cancel, { once: true })
    const timeout = setTimeout(cancel, imageTimeout)
    try {
      image.src = url
      await image.decode()
      return image
    } catch (_) {
      // A later snapshot refresh can retry the failed URL.
    } finally {
      clearTimeout(timeout)
      signal.removeEventListener("abort", cancel)
    }
  }
}
