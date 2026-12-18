// Opt-in acceptance on a trusted package. No global profile, debug port,
// remote assets, simulated game state or application test hooks.
import { spawn } from 'node:child_process'
import { once } from 'node:events'
import fs from 'node:fs'
import http from 'node:http'
import os from 'node:os'
import path from 'node:path'
import { setTimeout as wait } from 'node:timers/promises'

const root = path.resolve(process.argv[2])
const types = { '.html': 'text/html', '.mjs': 'text/javascript', '.wasm': 'application/wasm', '.ogg': 'audio/ogg', '.json': 'application/json' }
const server = http.createServer((req, res) => {
  const name = new URL(req.url, 'http://localhost').pathname
  const file = path.resolve(root, name === '/' ? 'index.html' : name.slice(1))
  if (!file.startsWith(root + path.sep) || !fs.statSync(file, { throwIfNoEntry: false })?.isFile()) {
    res.writeHead(404).end()
    return
  }
  res.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' })
  fs.createReadStream(file).pipe(res)
})
server.listen(0, '127.0.0.1')
await once(server, 'listening')
const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'park-browser-'))
const graphics = process.env.PARK_WEB_VULKAN === '1'
  ? ['--use-angle=vulkan', '--use-vulkan=native', '--enable-features=Vulkan', '--disable-vulkan-surface']
  : ['--enable-unsafe-swiftshader', '--use-angle=swiftshader']
const chrome = spawn(process.env.CHROMIUM || 'chromium', [
  '--headless', '--no-first-run', '--no-default-browser-check', '--disable-background-networking',
  '--disable-extensions', '--disable-component-update', '--disable-sync', '--mute-audio', '--remote-debugging-pipe',
  '--user-data-dir=' + profile, ...graphics, 'about:blank',
], { stdio: ['ignore', 'ignore', 'inherit', 'pipe', 'pipe'] })
let sequence = 0, sessionId, buffer = ''
const calls = new Map()
chrome.stdio[4].setEncoding('utf8').on('data', data => {
  const packets = (buffer + data).split('\0')
  buffer = packets.pop()
  for (const text of packets) {
    const { id, result, error } = JSON.parse(text)
    if (calls.has(id)) {
      const call = calls.get(id)
      calls.delete(id)
      if (error) call.reject(Error(error.message))
      else call.resolve(result)
    }
  }
})
function send(method, params = {}) {
  const id = ++sequence
  return new Promise((resolve, reject) => {
    calls.set(id, { resolve, reject })
    chrome.stdio[3].write(JSON.stringify({ id, sessionId, method, params }) + '\0')
    setTimeout(() => { if (calls.delete(id)) reject(Error('Timed out on ' + method)) }, 90000).unref()
  })
}
async function until(expression) {
  const end = Date.now() + 90000
  while (Date.now() < end) {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true })
    if (r.exceptionDetails) throw Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text)
    if (r.result.value) return
    await wait(200)
  }
  throw Error('The browser did not reach the expected state. ' + expression)
}
async function visit(y, suffix) {
  await until(`document.querySelector('canvas[aria-busy=false]') && document.querySelector('main').hidden`)
  const mouse = (type, buttons) => send('Input.dispatchMouseEvent', { type, x: 185, y, buttons, button: 'left', clickCount: 1 })
  await mouse('mousePressed', 1)
  await mouse('mouseReleased', 0)
  // Read the framebuffer on a real refresh before the browser discards it.
  await until(`new Promise(resolve => requestAnimationFrame(() => {
    const gl = document.querySelector('canvas').getContext('webgl2')
    const pixels = new Uint8Array(192 * 96 * 4)
    gl.readPixels(540, 300, 192, 96, gl.RGBA, gl.UNSIGNED_BYTE, pixels)
    resolve(gl.getError() === 0 && new Set(new Uint32Array(pixels.buffer)).size > 100)
  }))`)
  for (const type of ['rawKeyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: 'F5', code: 'F5' })
  await until(`new Promise((resolve, reject) => {
    const req = indexedDB.open('DinosaurPark.Zig')
    req.onerror = () => reject(req.error)
    req.onsuccess = () => {
      const db = req.result
      const read = db.transaction('files').objectStore('files').getAllKeys()
      read.onsuccess = () => resolve(read.result.some(key => key.endsWith('${suffix}')))
      db.close()
    }
  })`)
}
try {
  await once(chrome, 'spawn')
  const tab = await send('Target.createTarget', { url: 'about:blank' })
  sessionId = (await send('Target.attachToTarget', { ...tab, flatten: true })).sessionId
  await send('Emulation.setDeviceMetricsOverride', { width: 1280, height: 720, deviceScaleFactor: process.argv[3] === '--saves' ? 0.625 : 1, mobile: false })
  await send('Page.navigate', { url: 'http://127.0.0.1:' + server.address().port + '/' })
  // The shipping front page is centered in 1300 × 900 design units.
  // The example is the second row. Continue adds a row above New park.
  const titleRow = (index, count) => Math.round(0.8 * ((900 + 262 - count * 46 - (count - 1) * 8) / 2 + index * 54 + 23))
  if (process.argv[3] === '--saves') {
    const { compare } = await import('../../comparison/save_web.mjs')
    await compare({ send, until, titleRow, root, profile, url: 'http://127.0.0.1:' + server.address().port })
  } else {
    await visit(titleRow(1, 7), '.dps')
    await send('Page.reload')
    await wait(400)
    await visit(titleRow(0, 8), '.dps.bak')
    console.log('PASS browser rendered the example park, saved, continued after reload and backed up its first save.')
  }
} finally {
  if (chrome.pid && chrome.exitCode === null) {
    chrome.kill('SIGTERM')
    await Promise.race([once(chrome, 'exit'), wait(1500)])
    if (chrome.exitCode === null && !chrome.signalCode) chrome.kill('SIGKILL')
  }
  server.closeAllConnections()
  server.close()
  fs.rmSync(profile, { recursive: true, force: true, maxRetries: 4 })
}
