export function bindDocumentationAppearance(form, options) {
  const tools = form.querySelector(".dl-title-tools")
  if (!tools) return

  const choose = (field, value, menu) => {
    if (field === "cover_preset" && value) {
      form.querySelector(".dl-cover-actions [phx-click='cancel-header'], .dl-cover-actions [phx-click='remove-staged']")?.click()
    }
    const input = tools.querySelector(`input[name="page[${field}]"]`)
    input.value = value
    menu.open = false
    menu.querySelector("summary").focus()
    input.dispatchEvent(new Event("input", {bubbles: true}))
  }

  const filter = picker => {
    const query = picker.querySelector("[data-appearance-search]").value.trim()
    const category = picker.querySelector("[data-emoji-category][aria-pressed='true']")
    let found = false
    let exact = false
    const term = query.toLowerCase()

    for (const option of picker.querySelectorAll("[data-search-label]")) {
      const label = option.dataset.searchLabel.toLowerCase()
      option.hidden = query ? !label.includes(term) : Boolean(category && option.dataset.category !== category.dataset.emojiCategory)
      found ||= !option.hidden
      exact ||= label === term
    }

    const addStatus = picker.querySelector("[data-add-status]")
    if (addStatus) {
      addStatus.hidden = !query || exact
      addStatus.textContent = `Add “${query}”`
    }
    const categoryName = picker.querySelector("[data-emoji-category-name]")
    if (categoryName) {
      categoryName.textContent = query ? "Search results" : category.getAttribute("aria-label")
      picker.querySelector("[data-appearance-empty]").hidden = found
    }
  }

  tools.addEventListener("toggle", event => {
    if (!event.target.matches(".dl-appearance-menu[open]")) return
    const search = event.target.querySelector("[data-appearance-search]")
    if (!search) return
    filter(search.closest("[data-appearance-picker]"))
    if (document.activeElement === event.target.querySelector("summary")) search.focus()
  }, {...options, capture: true})

  tools.addEventListener("input", event => {
    if (!event.target.matches("[data-appearance-search]")) return
    event.stopPropagation()
    filter(event.target.closest("[data-appearance-picker]"))
  }, options)

  tools.addEventListener("keydown", event => {
    if (event.key !== "Enter" || !event.target.matches("[data-appearance-search]")) return
    event.preventDefault()
    const picker = event.target.closest("[data-appearance-picker]")
    const term = event.target.value.trim().toLowerCase()
    const exact = Array.from(picker.querySelectorAll("[data-search-label]")).find(option =>
      option.dataset.searchLabel.toLowerCase() === term
    )
    const choice = exact || picker.querySelector("[data-add-status]:not([hidden])") ||
      picker.querySelector("[data-search-label]:not([hidden])")
    choice?.click()
  }, options)

  tools.addEventListener("click", event => {
    const button = event.target.closest("button")
    if (!button) return
    const menu = button.closest(".dl-appearance-menu")
    if (button.dataset.appearanceField) choose(button.dataset.appearanceField, button.dataset.value, menu)
    if (button.hasAttribute("data-add-status")) {
      const status = menu.querySelector("[data-appearance-search]").value.trim()
      if (status) choose("status", status, menu)
    }
    if (button.dataset.emojiCategory) {
      const picker = button.closest("[data-appearance-picker]")
      for (const category of picker.querySelectorAll("[data-emoji-category]")) {
        category.setAttribute("aria-pressed", String(category === button))
      }
      picker.querySelector("[data-appearance-search]").value = ""
      filter(picker)
    }
  }, options)
}
