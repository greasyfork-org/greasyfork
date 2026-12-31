// A checkbox with data-select-all="name" toggles all checkboxes with that name in the same form.
document.addEventListener("change", (event) => {
  const name = event.target.dataset.selectAll
  if (!name) return

  event.target.form.querySelectorAll(`input[type="checkbox"][name="${name}"]`).forEach((checkbox) => {
    checkbox.checked = event.target.checked
  })
})
