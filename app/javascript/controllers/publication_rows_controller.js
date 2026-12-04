import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "template", "add", "count"]
  static values = { limit: Number }

  connect() {
    this.nextIndex = this.listTarget.children.length
    this.update()
  }

  add() {
    if (this.listTarget.children.length >= this.limitValue) return

    const row = this.templateTarget.content.cloneNode(true).firstElementChild
    const index = String(this.nextIndex++)
    for (const element of row.querySelectorAll("[id], [name], [for]")) {
      for (const attribute of ["id", "name", "for"]) {
        if (element.hasAttribute(attribute)) {
          element.setAttribute(attribute, element.getAttribute(attribute).replace("NEW_ROW", index))
        }
      }
    }
    this.listTarget.append(row)
    this.update()
    row.querySelector("input").focus()
  }

  remove(event) {
    if (this.listTarget.children.length <= 1) return

    const row = event.currentTarget.closest("[data-publication-row]")
    const next = row.nextElementSibling || row.previousElementSibling
    row.remove()
    this.update()
    next.querySelector("input").focus()
  }

  update() {
    const rows = this.listTarget.children
    this.addTarget.disabled = rows.length >= this.limitValue
    for (const row of rows) row.querySelector("button").disabled = rows.length <= 1
    if (this.hasCountTarget) this.countTarget.textContent = rows.length
  }
}
