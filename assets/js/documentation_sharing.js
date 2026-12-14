export function initializeDocumentationSharing() {
  document.addEventListener("click", async event => {
    const dialog = document.getElementById("doc-share-dialog")
    if (!dialog) return

    if (event.target.closest("[data-open-doc-share]")) {
      dialog.showModal()
      dialog.querySelector("[data-doc-clipboard-status]").textContent = ""
      return
    }

    const button = event.target.closest("[data-copy-doc-url]")
    if (!button || !dialog.contains(button)) return

    const input = document.getElementById(button.dataset.copyDocUrl)
    const status = dialog.querySelector("[data-doc-clipboard-status]")
    try {
      await navigator.clipboard.writeText(input.value)
      status.textContent = button.hasAttribute("data-doc-slack")
        ? "Link copied. Paste it into a Slack channel or message."
        : "Link copied."
    } catch {
      input.focus()
      input.select()
      status.textContent = "Copy the selected link with Ctrl+C or Command+C."
    }
  })
}
