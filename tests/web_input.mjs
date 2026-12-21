// Run with node tests/web_input.mjs [viewer-sdk] from the repository root.
// The Zig fixture only imports constants from the generated desktop SDK.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { controls } from '../src/web/input.mjs'

const sdk = process.argv[2] || execFileSync('src/viewer/setup.sh', { encoding: 'utf8' }).trim()
const work = mkdtempSync(join(tmpdir(), 'park-keys-'))
async function fixture() {
  const file = join(work, 'keys.wasm')
  try {
    execFileSync('zig', [
      'build-exe', '-j2', '--cache-dir', join(work, 'cache'), '-target', 'wasm32-freestanding',
      '-OReleaseSmall', '-fno-entry', '-rdynamic', '-femit-bin=' + file,
      '--dep', 'desktop', '--dep', 'web', '--dep', 'bindings',
      '-Mroot=src/tests/input_test.zig', '-Mdesktop=' + join(sdk, 'sdl.zig'),
      '-Mweb=src/web/sdl.zig', '-Mbindings=src/ui/bindings.zig',
    ], { stdio: 'inherit' })
    return (await WebAssembly.instantiate(readFileSync(file))).instance.exports
  } finally {
    rmSync(work, { recursive: true, force: true })
  }
}
const wasm = await fixture()
const data = new Uint8Array(wasm.memory.buffer, wasm.fixture())
const rows = new TextDecoder().decode(data.subarray(0, data.indexOf(0))).trim().split('\n')
const ids = new Map(rows.map(row => {
  const [name, number] = row.split('\t')
  return [name, Number(number)]
}))

const handlers = {}
const events = []
globalThis.document = { querySelector: () => ({}), addEventListener() {} }
globalThis.window = { addEventListener() {} }
const canvas = { addEventListener(name, handler) { handlers[name] = handler } }
controls(canvas, {}, assert.fail).connect({
  typing: () => false,
  input(type, code, flags) { events.push([type, code, flags]) },
}, { resume() {} })

// Independent DOM key names and normalized labels for nonprinting keys.
const special = {
  RETURN: ['Enter'], ESCAPE: ['Escape', 'Esc'], BACKSPACE: ['Backspace'], TAB: ['Tab'], SPACE: ['Space'],
  DELETE: ['Delete'], CAPSLOCK: ['CapsLock', 'Caps Lock'], PAUSE: ['Pause'], INSERT: ['Insert'],
  HOME: ['Home'], END: ['End'], PAGEUP: ['PageUp', 'Page Up'], PAGEDOWN: ['PageDown', 'Page Down'],
  LEFT: ['ArrowLeft', 'Left'], UP: ['ArrowUp', 'Up'], RIGHT: ['ArrowRight', 'Right'], DOWN: ['ArrowDown', 'Down'],
  KP_DIVIDE: ['NumpadDivide', 'Num /'], KP_MULTIPLY: ['NumpadMultiply', 'Num *'],
  KP_MINUS: ['NumpadSubtract', 'Num -'], KP_PLUS: ['NumpadAdd', 'Num +'],
  KP_ENTER: ['NumpadEnter', 'Num Enter'], KP_PERIOD: ['NumpadDecimal', 'Num .'],
}
for (let i = 0; i < 10; ++i) special['KP_' + i] = ['Numpad' + i, 'Num ' + i]
for (let i = 1; i <= 12; ++i) special['F' + i] = ['F' + i]
for (const [mod, dom, label, flag, mask] of [
  ['CTRL', 'Control', 'Ctrl', 'ctrlKey', 64], ['SHIFT', 'Shift', 'Shift', 'shiftKey', 1],
  ['ALT', 'Alt', 'Alt', 'altKey', 256], ['GUI', 'Meta', 'GUI', 'metaKey', 1024],
]) {
  for (const side of ['Left', 'Right']) special[side[0] + mod] = [dom + side, label, flag, mask]
}
for (const name of Object.keys(special)) assert(ids.has(name), name)
const supported = new Set(ids.values())
for (let code = 33; code <= 126; ++code) {
  if (code < 65 || code > 90) assert(supported.has(code), 'missing ASCII ' + code)
}
assert(wasm.descends(ids.get('C')))
assert(!wasm.descends(ids.get('LCTRL')))
for (const row of rows) {
  const [name, number, label] = row.split('\t')
  const value = Number(number)
  let code, key, expected, flag, mask
  if (value >= 33 && value <= 126) {
    key = String.fromCharCode(value).toUpperCase()
    expected = key
    code = /[A-Z]/.test(key) ? 'Key' + key : /[0-9]/.test(key) ? 'Digit' + key : 'Unidentified'
  } else {
    [code, expected = code, flag, mask = 0] = special[name]
    key = code
  }
  assert.equal(label, expected, name)
  const event = { code, key, preventDefault() {} }
  if (flag) event[flag] = true
  handlers.keydown(event)
  handlers.keyup(event)
  assert.deepEqual(events.splice(0), [[1, value, mask || 0], [0, value, mask || 0]], name)
  const normal = flag ? ids.get('L' + name.slice(1)) : value
  assert.equal(wasm.bind(value, false), name === 'ESCAPE' ? 0 : normal, name)
  assert.equal(wasm.bind(value, true), name === 'ESCAPE' || flag === 'ctrlKey' ? 0 : normal, name)
}
assert.equal(wasm.bind(ids.get('F12'), true), ids.get('F12'))
assert(wasm.descends(ids.get('F12')))
assert(!wasm.descends(ids.get('C')))
console.log('PASS', rows.length, 'browser key translations, desktop constants, labels and wasm bindings')
