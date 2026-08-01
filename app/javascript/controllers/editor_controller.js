import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["textarea"]

  connect() {
    if (typeof toastui === "undefined" || typeof toastui.Editor === "undefined") {
      setTimeout(() => this.connect(), 100)
      return
    }

    this.editor = new toastui.Editor({
      el: this.element.querySelector("#editor-container"),
      height: "500px",
      initialEditType: "markdown",
      previewStyle: "vertical",
      initialValue: this.textareaTarget.value,
      events: {
        change: () => {
          this.textareaTarget.value = this.editor.getMarkdown()
        }
      }
    })
    this.textareaTarget.style.display = "none"
  }

  disconnect() {
    if (this.editor) {
      this.editor.destroy()
    }
  }
}