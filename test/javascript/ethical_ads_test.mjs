import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { test } from 'node:test'
import vm from 'node:vm'

const source = await readFile(new URL('../../app/javascript/ethical-ads.js', import.meta.url), 'utf8')

async function setup({ directScript = null, manualPlacement = null, allowFallback = true } = {}) {
  const callbacks = []
  const events = []
  const appendedScripts = []
  const document = {
    getElementById: () => directScript,
    querySelector: (selector) => selector === '[data-ea-manual="true"]' ? manualPlacement : null,
    createElement: () => ({}),
    head: { appendChild: (script) => appendedScripts.push(script) },
  }
  const context = vm.createContext({
    document,
    window: {},
    console: {
      log: () => { throw new Error('Unexpected console log') },
      warn: () => { throw new Error('Unexpected console warning') },
      error: () => { throw new Error('Unexpected console error') },
    },
    gtag: (...args) => events.push(args),
    setTimeout: () => { throw new Error('Unexpected polling timer') },
  })
  const onload = new vm.SyntheticModule(['default'], function () {
    this.setExport('default', (callback) => callbacks.push(callback))
  }, { context })
  const adsense = new vm.SyntheticModule(['prepareAdsenseFallback'], function () {
    this.setExport('prepareAdsenseFallback', async (load) => allowFallback && await load())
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
  client(context)
  load()
  await Promise.resolve()
  assert.equal(events[0][2].ea_campaign_type, 'paid')
})

test('shows EthicalAds when fallback preparation succeeds', async () => {
  const container = { style: {} }
  const { callbacks, context, events, appendedScripts } = await setup({ manualPlacement: { closest: () => container } })
  callbacks.forEach((callback) => callback())
  await new Promise(setImmediate)
  let loads = 0
  client(context).load = () => { loads++ }
  appendedScripts[0].onload()
  await new Promise(setImmediate)
  assert.equal(loads, 1)
  assert.equal(events[0][2].ea_campaign_type, 'paid')
  assert.equal(container.style.display, 'block')
})

test('does not load EthicalAds when fallback preparation is denied', async () => {
  const { callbacks, appendedScripts } = await setup({ manualPlacement: {}, allowFallback: false })
  callbacks.forEach((callback) => callback())
  await new Promise(setImmediate)
  assert.equal(appendedScripts.length, 0)
})

test('reports fallback script errors without showing an ad', async () => {
  const container = { style: {} }
  const { callbacks, events, appendedScripts } = await setup({ manualPlacement: { closest: () => container } })
  callbacks.forEach((callback) => callback())
  await new Promise(setImmediate)
  appendedScripts[0].onerror()
  await new Promise(setImmediate)
  assert.equal(events[0][1], 'EthicalAds placement')
  assert.equal(events[0][2].ea_campaign_type, '(error)')
  assert.equal(container.style.display, undefined)
})
