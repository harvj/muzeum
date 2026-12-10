import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["color", "status"]
  static values = { colors: Array }

  connect() { this.restore() }

  choose(event) {
    const input = event.target
    if (input.checked && this.selected.length >= 2) {
      input.checked = false
      this.statusTarget.textContent = "Choose up to two colors. Remove one before adding another."
      return
    }

    this.selected = this.selected.filter(color => color !== input.value)
    if (input.checked) this.selected.push(input.value)
    this.update()
  }

  restore() {
    this.selected = this.colorsValue.slice(0, 2)
    this.update()
  }

  serialize(event) {
    const key = "musical_identity[colors][]"
    event.formData.delete(key)
    this.selected.forEach(color => event.formData.append(key, color))
  }

  update() {
    this.colorTargets.forEach(input => {
      const index = this.selected.indexOf(input.value)
      input.checked = index >= 0
      if (index >= 0) input.setAttribute("aria-description", index === 0 ? "Primary color" : "Secondary color")
      else input.removeAttribute("aria-description")
      input.parentElement.querySelector(".identity-choice-order").textContent = index < 0 ? "" : index + 1
    })
    this.statusTarget.textContent = ""
  }
}
