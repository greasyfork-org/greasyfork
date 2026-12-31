import onload from '~/onload'

function init() {
  const modal = document.querySelector('#ai-explanation-warning')
  if (!modal) return

  const continueLink = modal.querySelector('.ai-explanation-continue')
  document.querySelectorAll('.ai-explanation-link').forEach((link) => {
    link.addEventListener('click', (event) => {
      event.preventDefault()
      continueLink.href = link.href
      modal.showModal()
    })
  })
}

onload(init)
