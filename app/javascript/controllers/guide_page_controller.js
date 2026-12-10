import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() { this.reveal() }

  reveal() {
    const id = location.hash.slice(1)
    const entry = document.getElementById(id)
    if (entry instanceof HTMLDetailsElement && this.element.contains(entry)) entry.open = true
  }
}
