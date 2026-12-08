const waitForAdsenseLoad = () => {
  const script = document.getElementById('adsense-script')
  if (!script) {
    return Promise.resolve('missing')
  }

  if (script.dataset.loadStatus) {
    return Promise.resolve(script.dataset.loadStatus)
  }

  return new Promise((resolve) => {
    const finish = (status) => {
      clearTimeout(timeout)
      script.removeEventListener('load', onLoad)
      script.removeEventListener('error', onError)
      resolve(status)
    }
    const onLoad = () => finish('loaded')
    const onError = () => finish('failed')
    const timeout = setTimeout(() => finish('timeout'), 10000)

    script.addEventListener('load', onLoad)
    script.addEventListener('error', onError)
  })
}

const autoAdSelector = '.google-auto-placed, ins.adsbygoogle:not([data-explicit-adsense]), iframe[id^="aswift_"], iframe[id^="google_ads_iframe_"]'

const explicitAdsensePlacements = () => Array.from(document.querySelectorAll('ins.adsbygoogle[data-explicit-adsense]'))

const containsAutoAd = (root) => {
  const candidates = Array.from(root.querySelectorAll(autoAdSelector))
  if (root.matches?.(autoAdSelector)) {
    candidates.push(root)
  }
  return candidates.some((element) => !element.closest('[data-explicit-adsense]'))
}

const hasAdsenseAutoAds = () => containsAutoAd(document)

const waitForUnfilledAdsense = () => {
  if (hasAdsenseAutoAds()) {
    return Promise.resolve(false)
  }

  return new Promise((resolve) => {
    let autoAdDetected = false
    const checkMutations = (mutations) => {
      autoAdDetected ||= mutations.some((mutation) => {
        if (mutation.type === 'attributes') {
          return containsAutoAd(mutation.target)
        }
        return Array.from(mutation.addedNodes).some((node) => node.nodeType === 1 && containsAutoAd(node))
      })
    }

    const observer = new MutationObserver(checkMutations)
    observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'id'] })

    setTimeout(() => {
      checkMutations(observer.takeRecords())
      observer.disconnect()
      const placements = explicitAdsensePlacements()
      resolve(!autoAdDetected && !hasAdsenseAutoAds() && placements.length > 0 && placements.every((ad) => ad.dataset.adStatus === 'unfilled'))
    }, 5000)
  })
}

// Checks AdSense, loads a fallback without displaying it, and returns whether it can be shown.
export const prepareAdsenseFallback = async (loadFallback) => {
  const status = await waitForAdsenseLoad()
  if (status !== 'failed' && status !== 'loaded') {
    if (typeof gtag !== 'undefined') {
      gtag('event', 'AdSense load', { 'adsense_load_status': status })
    }
    return false
  }

  if (status === 'loaded' && !await waitForUnfilledAdsense()) {
    return false
  }

  const placements = explicitAdsensePlacements()
  if (placements.length === 0) {
    if (typeof gtag !== 'undefined') {
      gtag('event', 'AdSense fallback', { 'adsense_fallback_status': 'missing placements' })
    }
    return false
  }
  if (hasAdsenseAutoAds() || placements.some((ad) => (
    status === 'loaded' ? ad.dataset.adStatus !== 'unfilled' : ad.dataset.adStatus === 'filled' || ad.querySelector('iframe')
  ))) {
    return false
  }

  const originalDisplays = placements.map((ad) => ad.style.display)
  placements.forEach((ad) => {
    if (status === 'failed') {
      ad.remove()
    } else {
      ad.style.display = 'none'
    }
  })

  if (!await loadFallback()) {
    return false
  }
  // AdSense may have inserted an ad while the fallback script was loading.
  if (hasAdsenseAutoAds() || (status === 'loaded' && placements.some((ad) => ad.dataset.adStatus !== 'unfilled'))) {
    if (status === 'loaded') {
      placements.forEach((ad, index) => { ad.style.display = originalDisplays[index] })
    }
    return false
  }
  return true
}
