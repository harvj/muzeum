import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["dialog", "form", "title", "artist", "time", "cancel", "error"]

  open(event) {
    this.trigger = event.currentTarget
    const { playUrl, playTitle, playArtist, playTime } = this.trigger.dataset
    this.formTarget.action = playUrl
    this.titleTarget.textContent = playTitle
    this.artistTarget.textContent = playArtist
    this.timeTarget.dateTime = playTime
    this.timeTarget.textContent = new Intl.DateTimeFormat(undefined, {
      dateStyle: "medium", timeStyle: "short"
    }).format(new Date(playTime))
    this.errorTarget.hidden = true
    this.dialogTarget.showModal()
  }

  pending() { this.cancelTarget.disabled = true }
  finished(event) {
    this.cancelTarget.disabled = false
    this.errorTarget.hidden = event.detail.success
  }

  dismiss() { this.dialogTarget.close() }
  cancel(event) { if (this.cancelTarget.disabled) event.preventDefault() }
  closed() { this.trigger?.focus() }
}
