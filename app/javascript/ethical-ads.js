import onload from '~/onload'
import { prepareAdsenseFallback } from '~/adsense'

function setupEthicalAdsFallback() {
  window.ethicalads.wait.then((placements) => {
    if (typeof gtag !== 'undefined') {
      gtag('event', 'EthicalAds placement', {
        'ea_campaign_type': placements[0]?.response?.campaign_type || '(none)',
      });
    }

    if (placements.length == 0) {
      switchToEaFallback()
    }
  })
}

const switchToEaFallback = function() {
  let placeholder = document.querySelector(".ea-fallback")
  if (!placeholder) {
    return
  }
  placeholder.classList.remove('ea-fallback')

  let element = document.createElement(placeholder.getAttribute('data-element-name'))
  placeholder.removeAttribute('data-element-name')

  Array.from(placeholder.attributes).forEach((attr) => element.setAttributeNode(attr.cloneNode(true)))

  let parent = placeholder.parentNode

  if (placeholder.dataset['parentId']) {
    let createdParent = document.createElement('div')
    createdParent.id = placeholder.dataset['parentId']
    createdParent.appendChild(element)
    element = createdParent
  }

  parent.insertBefore(element, placeholder)
  parent.removeChild(placeholder)
  parent.style.display = "block"

  let ethicalAdsElement = document.querySelector(".ethical-ads")
  ethicalAdsElement.parentNode.removeChild(ethicalAdsElement)
}
window.switchToEaFallback = switchToEaFallback

const loadEthicalAds = () => new Promise((resolve) => {
  const script = document.createElement('script')
  script.onload = () => resolve(true)
  script.onerror = () => {
    if (typeof gtag !== 'undefined') {
      gtag('event', 'EthicalAds placement', { 'ea_campaign_type': '(error)' })
    }
    resolve(false)
  }
  script.src = 'https://media.ethicalads.io/media/client/ethicalads.min.js'
  document.head.appendChild(script)
})

const fallbackAdsenseToEa = async (placement) => {
  if (!await prepareAdsenseFallback(loadEthicalAds)) {
    return
  }
  placement.closest('.ad-ea').style.display = "block"
  setupEthicalAdsFallback()
  ethicalads.load()
}

const fallbackAdsenseToEaIfAvailable = () => {
  const placement = document.querySelector('[data-ea-manual="true"]')
  if (placement) {
    fallbackAdsenseToEa(placement)
  }
}

onload(() => {
  const script = document.getElementById('ethicalads-script')
  if (!script) {
    return
  }
  if (typeof window.ethicalads !== "undefined") {
    setupEthicalAdsFallback()
  } else {
    script.addEventListener('load', setupEthicalAdsFallback, { once: true })
  }
})
onload(fallbackAdsenseToEaIfAvailable)