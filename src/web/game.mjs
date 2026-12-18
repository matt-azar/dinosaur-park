import { Files, Profile } from './files.mjs'
import { controls } from './input.mjs'
import { renderer } from './renderer.mjs'
import { decode, speakers } from './audio.mjs'

const canvas = document.querySelector('canvas')
const loading = document.querySelector('main')
const progress = document.querySelector('progress')
const status = document.querySelector('p')
const notice = document.querySelector('#notice')
const files = new Files()
const input = controls(canvas, files, warn)
let current
const profile = new Profile((reason, park, design) => {
  if (park) current?.temporarySave()
  const advice = design && !park
    ? 'Copy design preserves the rules. Island edits are temporary.'
    : 'Use Load park → Export before closing.'
  warn([reason, 'Changes only last in this tab.', advice].filter(Boolean).join(' '))
})
let stopped = false, sound, fault = ''
notice.onclick = () => { notice.hidden = true; canvas.focus() }

function warn(message) {
  notice.textContent = message
  notice.hidden = false
  console.warn(message)
}
function download(name, bytes) {
  const link = document.createElement('a')
  link.href = URL.createObjectURL(new Blob([bytes], { type: 'application/octet-stream' }))
  link.download = name
  link.click()
  setTimeout(() => URL.revokeObjectURL(link.href), 15000)
}
function fatal(error) {
  if (stopped) return
  stopped = true
  input.disable()
  sound?.stop()
  console.error(error)
  status.textContent = 'Dinosaur Park stopped. ' + (fault || error.message) + ' Reload the page to try again.'
  loading.hidden = false
  progress.hidden = true
  canvas.setAttribute('aria-busy', 'false')
}
async function get(path) {
  const res = await fetch(path)
  if (!res.ok) throw new Error('Cannot load ' + path + ' (' + res.status + ').')
  return new Uint8Array(await res.arrayBuffer())
}
async function json(path) { return JSON.parse(new TextDecoder().decode(await get(path))) }
function setSize() {
  const dpr = window.devicePixelRatio || 1
  const w = Math.max(1, Math.round(canvas.clientWidth * dpr))
  const h = Math.max(1, Math.round(canvas.clientHeight * dpr))
  if (canvas.width === w && canvas.height === h) return false
  canvas.width = w
  canvas.height = h
  return true
}
function advance(message, value) {
  status.textContent = message
  progress.value = value
  return new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)))
}
async function run() {
  setSize()
  canvas.addEventListener('webglcontextlost', e => { e.preventDefault(); fatal(new Error('The graphics context was lost.')) })
  window.addEventListener('beforeunload', e => {
    if (profile.pending || profile.temporary) { e.preventDefault(); e.returnValue = '' }
  })
  const profileReady = profile.load(files).catch(() => {
    profile.failed = true
    profile.failure('Local saves are unavailable.')
  })
  const gameReady = get('park.wasm').then(bytes => WebAssembly.compile(bytes))
  const artReady = get('models.dpk').then(bytes => files.add('models.dpk', bytes))
  const content = await json('assets.json')
  const audioReady = decode(files, get, content.sounds).catch(error => {
    warn('Some sounds could not load. ' + error.message)
  })
  const dataReady = Promise.all(content.files.map(async path => files.add(path, await get(path))))
  await advance('Preparing the landscape…', 0.08)
  const graphics = renderer(canvas, files, await json('shaders.json'))
  await advance('Loading animals, buildings and sounds…', 0.25)
  await Promise.all([profileReady, artReady, dataReady, audioReady])
  await advance('Starting the park…', 0.68)
  const { exports: game } = await WebAssembly.instantiate(await gameReady, {
    browser: { ...graphics, ...input.imports, clock: () => performance.now(), focused: () => !document.hidden && document.hasFocus(), problem: (p, n) => { fault = files.string(p, n) } },
    wasi_snapshot_preview1: files.imports(),
  })
  files.memory = game.memory
  await advance('Opening the collection…', 0.90)
  if (!game.boot(canvas.width, canvas.height, files.nodes.has('starter.save'), files.nodes.has('showcase.save'))) throw new Error(fault)
  for (const key of files.nodes.keys()) if (key.startsWith('assets/sounds/')) files.nodes.delete(key)
  sound = speakers(game, warn)
  current = game
  input.connect(game, sound)
  loading.hidden = true
  canvas.setAttribute('aria-busy', 'false')
  function draw(now) {
    if (stopped) return
    try {
      if (setSize()) game.resize(canvas.width, canvas.height)
      if (!document.hidden) {
        if (!game.frame(now)) throw new Error(fault)
        files.flush(profile, download)
      }
      requestAnimationFrame(draw)
    } catch (error) { fatal(error) }
  }
  requestAnimationFrame(draw)
}
run().catch(fatal)
