import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'
import vm from 'node:vm'

const source = await readFile(new URL('../../app/javascript/adsense.js', import.meta.url), 'utf8')
const tick = () => new Promise(setImmediate)

function placement(adStatus, iframe = null) {
  return {
    dataset: { adStatus },
    style: { display: 'block' },
    querySelector: () => iframe,
    remove() { this.removed = true },
  }
}

async function setup(loadStatus, { placements = [], autoAds = [], missing = false } = {}) {
  const listeners = new Map()
  const events = []
  let timer
  let delay
  let cleared = false
  let observer
  const script = {
    dataset: loadStatus ? { loadStatus } : {},
    addEventListener: (event, callback) => listeners.set(event, callback),
    removeEventListener: (event) => listeners.delete(event),
  }
  const context = vm.createContext({
    document: {
      getElementById: () => missing ? null : script,
      documentElement: {},
      querySelectorAll: (selector) => selector === 'ins.adsbygoogle[data-explicit-adsense]' ? placements : autoAds,
    },
    MutationObserver: class {
      constructor(callback) { observer = this; this.callback = callback; this.records = [] }
      observe() {}
      disconnect() { this.disconnected = true }
      takeRecords() { return this.records }
    },
    setTimeout: (callback, milliseconds) => { timer = callback; delay = milliseconds; return 1 },
    clearTimeout: () => { cleared = true },
    gtag: (...args) => events.push(args),
  })
  const module = new vm.SourceTextModule(source, { context })
  await module.link(() => {})
  await module.evaluate()
  return {
    prepare: module.namespace.prepareAdsenseFallback,
    listeners,
    events,
    timeout: () => timer(),
    timerCleared: () => cleared,
    delay: () => delay,
    observer: () => observer,
  }
}

test('removes placements before loading a fallback after AdSense fails', async () => {
  const ad = placement()
  const { prepare } = await setup('failed', { placements: [ad] })
  assert.equal(await prepare(async () => {
    assert.equal(ad.removed, true)
    return true
  }), true)
})

test('handles a late AdSense failure and cleans up listeners and timeout', async () => {
  const ad = placement()
  const { prepare, listeners, timerCleared } = await setup(null, { placements: [ad] })
  const result = prepare(async () => true)
  listeners.get('error')()
  assert.equal(await result, true)
  assert.equal(ad.removed, true)
  assert.equal(listeners.size, 0)
  assert.equal(timerCleared(), true)
})

test('stops waiting on timeout and reports it without loading a fallback', async () => {
  const { prepare, listeners, timeout, timerCleared, events } = await setup()
  const result = prepare(() => { throw new Error('Unexpected fallback') })
  timeout()
  assert.equal(await result, false)
  assert.equal(listeners.size, 0)
  assert.equal(timerCleared(), true)
  assert.equal(events[0][2].adsense_load_status, 'timeout')
})

test('reports a missing AdSense script', async () => {
  const { prepare, events } = await setup(null, { missing: true })
  assert.equal(await prepare(() => { throw new Error('Unexpected fallback') }), false)
  assert.equal(events[0][2].adsense_load_status, 'missing')
})

test('requires every explicit placement to be unfilled after five seconds', async () => {
  for (const [statuses, expected] of [
    [['unfilled', 'unfilled'], true],
    [['unfilled', 'filled'], false],
    [['unfilled', undefined], false],
    [[], false],
  ]) {
    const placements = statuses.map((status) => placement(status))
    const { prepare, timeout, delay, observer } = await setup('loaded', { placements })
    const result = prepare(async () => {
      assert.ok(placements.every((ad) => ad.style.display === 'none'))
      return true
    })
    await tick()
    assert.equal(delay(), 5000)
    timeout()
    assert.equal(await result, expected)
    assert.equal(observer().disconnected, true)
  }
})

test('rejects fallback when an Auto ad is present or was added during the wait', async () => {
  const placements = [placement('unfilled')]
  const existing = await setup('loaded', { placements, autoAds: [{ closest: () => null }] })
  assert.equal(await existing.prepare(() => { throw new Error('Unexpected fallback') }), false)

  const added = await setup('loaded', { placements })
  const result = added.prepare(() => { throw new Error('Unexpected fallback') })
  await tick()
  const node = { nodeType: 1, matches: () => true, querySelectorAll: () => [], closest: () => null }
  added.observer().records.push({ type: 'childList', addedNodes: [node] })
  added.timeout()
  assert.equal(await result, false)
})

test('ignores AdSense frames inside an explicit placement', async () => {
  const ad = placement('unfilled')
  const { prepare, timeout } = await setup('loaded', { placements: [ad], autoAds: [{ closest: () => ad }] })
  const result = prepare(async () => true)
  await tick()
  timeout()
  assert.equal(await result, true)
})

test('restores placements if an Auto ad appears while the fallback loads', async () => {
  const ad = placement('unfilled')
  const autoAds = []
  const { prepare, timeout } = await setup('loaded', { placements: [ad], autoAds })
  let finishLoading
  const result = prepare(() => new Promise((resolve) => { finishLoading = resolve }))
  await tick()
  timeout()
  await tick()
  assert.equal(ad.style.display, 'none')
  autoAds.push({ closest: () => null })
  finishLoading(true)
  assert.equal(await result, false)
  assert.equal(ad.style.display, 'block')
})

test('does not fall back if an AdSense placement contains an ad', async () => {
  for (const ad of [placement('filled'), placement(undefined, {})]) {
    const { prepare } = await setup('failed', { placements: [ad] })
    assert.equal(await prepare(() => { throw new Error('Unexpected fallback') }), false)
  }
})
