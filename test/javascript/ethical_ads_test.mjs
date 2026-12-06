import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'
import vm from 'node:vm'

const source = await readFile(new URL('../../app/javascript/ethical-ads.js', import.meta.url), 'utf8')

async function setup({ directScript = null, unfilled = false, manualPlacement = null } = {}) {
  const callbacks = []
  const events = []
  const appendedScripts = []
  const document = {
    getElementById: () => directScript,
    querySelector: (selector) => selector === '[data-ea-manual="true"]' ? manualPlacement : null,
    querySelectorAll: () => [],
    createElement: () => ({}),
    head: { appendChild: (script) => appendedScripts.push(script) },
  }
  const context = vm.createContext({
    document,
    window: {},
    console,
    gtag: (...args) => events.push(args),
    setTimeout: () => { throw new Error('Unexpected polling timer') },
  })
  const onload = new vm.SyntheticModule(['default'], function () {
    this.setExport('default', (callback) => callbacks.push(callback))
  }, { context })
  const adsense = new vm.SyntheticModule(['allAdsenseUnfilled'], function () {
    this.setExport('allAdsenseUnfilled', async () => unfilled)
  }, { context })
  const module = new vm.SourceTextModule(source, { context })
  await module.link((specifier) => specifier === '~/onload' ? onload : adsense)
  await module.evaluate()
  return { callbacks, context, events, appendedScripts }
}

function client(context) {
  const ethicalads = {
    wait: Promise.resolve([{ response: { campaign_type: 'paid' } }]),
    load: () => {},
  }
  context.window.ethicalads = ethicalads
  context.ethicalads = ethicalads
  return ethicalads
}

test('does not wait for EthicalAds on pages without its script', async () => {
  const { callbacks, events } = await setup()
  callbacks.forEach((callback) => callback())
  assert.equal(events.length, 0)
})

test('observes an already loaded EthicalAds script', async () => {
  const { callbacks, context, events } = await setup({ directScript: {} })
  client(context)
  callbacks[0]()
  await Promise.resolve()
  assert.equal(events[0][2].ea_campaign_type, 'paid')
})

test('observes a late EthicalAds load without polling', async () => {
  let load
  const directScript = {
    addEventListener: (event, callback) => {
      assert.equal(event, 'load')
      load = callback
    },
  }
  const { callbacks, context, events } = await setup({ directScript })
  callbacks[0]()
  assert.equal(events.length, 0)
  client(context)
  load()
  await Promise.resolve()
  assert.equal(events[0][2].ea_campaign_type, 'paid')
})

test('observes EthicalAds loaded as an AdSense fallback', async () => {
  const container = { style: {} }
  const manualPlacement = { closest: () => container }
  const { callbacks, context, events, appendedScripts } = await setup({ unfilled: true, manualPlacement })
  callbacks.forEach((callback) => callback())
  await new Promise(setImmediate)
  let loads = 0
  client(context).load = () => { loads++ }
  appendedScripts[0].onload()
  await Promise.resolve()
  assert.equal(loads, 1)
  assert.equal(events[0][2].ea_campaign_type, 'paid')
  assert.equal(container.style.display, 'block')
})
