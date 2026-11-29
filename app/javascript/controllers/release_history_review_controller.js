import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["selection", "choice", "count", "submit"]

  connect() {
    this.update()
  }

  update() {
    const selected = this.selectionTargets.filter(input => input.checked)
    this.choiceTargets.forEach(choice => {
      choice.required = selected.some(input => choice.id === input.id.replace("history-", "history-choice-"))
    })
    if (this.hasCountTarget) this.countTarget.textContent = `${selected.length} selected`
    if (this.hasSubmitTarget) this.submitTarget.disabled = selected.length === 0 ||
      this.choiceTargets.some(choice => choice.required && !choice.value)
  }
}
