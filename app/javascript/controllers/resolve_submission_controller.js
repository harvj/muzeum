import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["status"]

  start(event) {
    if (!event.detail.formSubmission.submitter?.classList.contains("resolution-primary")) return

    this.element.setAttribute("aria-busy", "true")
    this.statusTarget.textContent = "Saving the recording decision…"
  }

  finish() {
    this.element.removeAttribute("aria-busy")
    this.statusTarget.textContent = ""
  }
}
