export function initializeCodeCopy() {
  document.addEventListener("mousedown", event => {
    if (event.target.closest("[data-copy-code]")) event.preventDefault()
  })
  document.addEventListener("click", async event => {
    const share = event.target.closest("[data-reader-copy]")
    if (share) {
      try {
        await navigator.clipboard.writeText(location.href)
        document.querySelector("[data-reader-copy-status]").textContent = "Page link copied"
        share.title = "Page link copied"
      } catch {
        window.prompt("Copy page link", location.href)
      }
      return
    }
    const button = event.target.closest("[data-copy-code]")
    if (!button) return
    const code = button.closest(".dl-numbered-code")?.querySelector(".dl-code-block code")
    if (!code) return
    try {
      await navigator.clipboard.writeText(code.textContent)
      button.setAttribute("aria-label", "Code copied")
      button.title = "Code copied"
      button.dataset.copied = "true"
    } catch {
      button.setAttribute("aria-label", "Copy failed. Select the code and copy it.")
      button.title = "Copy failed. Select the code and copy it."
    }
  })
  document.addEventListener("pointerleave", event => {
    const button = event.target
    if (!button.matches?.("[data-copy-code]")) return
    button.removeAttribute("data-copied")
    button.setAttribute("aria-label", "Copy code")
    button.title = "Copy code"
  }, true)
}
