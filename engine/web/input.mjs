// SDL-compatible key codes. Letters and punctuation follow the keyboard
// layout, while function keys, navigation and modifiers retain their IDs.
const scan = 0x40000000
const special = {
  Backspace: 8, Tab: 9, Enter: 13, Escape: 27, Delete: 127, Space: 32,
  ArrowRight: scan + 79, ArrowLeft: scan + 80, ArrowDown: scan + 81, ArrowUp: scan + 82,
  Home: scan + 74, End: scan + 77, PageUp: scan + 75, PageDown: scan + 78,
  NumpadEnter: scan + 88, NumpadAdd: scan + 87, NumpadSubtract: scan + 86,
  ControlLeft: scan + 224, ControlRight: scan + 228, ShiftLeft: scan + 225,
  ShiftRight: scan + 229, AltLeft: scan + 226, AltRight: scan + 230, CapsLock: scan + 57,
}
for (let i = 1; i <= 12; i++) special['F' + i] = scan + 57 + i
function keyCode(e) {
  if (special[e.code]) return special[e.code]
  if (e.code.startsWith('Digit')) return e.code.charCodeAt(5)
  if (e.key.length === 1 && e.key.charCodeAt(0) < 128) return e.key.toLowerCase().charCodeAt(0)
  if (e.code.startsWith('Key')) return e.code.toLowerCase().charCodeAt(3)
  return 0
}
function mods(e) {
  return (e.shiftKey ? 1 : 0) | (e.ctrlKey ? 64 : 0) | (e.altKey ? 256 : 0) | (e.metaKey ? 1024 : 0)
}
export function controls(canvas, files, warn) {
  let engine, speakers, locked = false, inactive = false, freeLook = false, lastEscape = -Infinity
  const encoder = new TextEncoder(), keys = new Map()
  const select = document.querySelector('input[type=file]')
  function event(type, code = 0, flags = 0, x = 0, y = 0, dx = 0, dy = 0, repeat = false, text = '') {
    if (!engine || inactive) return
    const buf = new Uint8Array(engine.memory.buffer, engine.inputBuffer(), 256)
    const length = text ? encoder.encodeInto(text, buf).written : 0
    engine.input(type, code, flags, x, y, dx, dy, repeat, length)
  }
  function key(e, down) {
    const code = keys.get(e.code) || keyCode(e)
    if (!code || e.isComposing) return
    if (down && (e.ctrlKey || e.metaKey) && code === 118) return // browser paste event
    if (down && !e.repeat) keys.set(e.code, code)
    if (!down) keys.delete(e.code)
    e.preventDefault()
    if (down) speakers.resume()
    if (down && code === 27) lastEscape = performance.now()
    event(down ? 1 : 0, code, mods(e), 0, 0, 0, 0, e.repeat)
    if (down && engine.typing() && !e.ctrlKey && !e.metaKey && !e.altKey && e.key.length === 1)
      event(7, 0, mods(e), 0, 0, 0, 0, false, e.key)
  }
  function unlocked() {
    if (locked && !freeLook) warn('Mouse capture is unavailable. Move inside the game to look around.')
    freeLook = true
  }
  function lock() {
    if (!locked || document.pointerLockElement === canvas) return
    if (!canvas.requestPointerLock) return unlocked()
    try { canvas.requestPointerLock()?.catch(unlocked) } catch { unlocked() }
  }
  function pointer(e, type) {
    e.preventDefault()
    if (type === 3) {
      canvas.focus()
      speakers.resume()
      if (locked && !freeLook && document.pointerLockElement !== canvas) { lock(); return }
      if (!locked || freeLook) canvas.setPointerCapture(e.pointerId)
    }
    const box = canvas.getBoundingClientRect()
    const sx = canvas.width / box.width, sy = canvas.height / box.height
    event(type, e.button + 1, mods(e), (e.clientX - box.left) * sx, (e.clientY - box.top) * sy, e.movementX * sx, e.movementY * sy)
  }
  function blur() {
    keys.clear()
    event(6)
    engine?.resetClock()
  }
  async function importFile(file) {
    if (!file) return
    try {
      if (!file.name.toLowerCase().endsWith('.save')) throw new Error('Choose an exported .save park.')
      if (file.size > 128 * 1024 * 1024) throw new Error('This save exceeds the browser import limit.')
      // Never shadow packaged starter/showcase files. Leave enough room for
      // a complete UTF-8 path inside the event queue's 256-byte text slot.
      const label = file.name.slice(0, -5).replace(/[\\/]/g, '_')
      const path = 'imports/' + [...label].slice(0, 60).join('') + '.save'
      files.add(path, new Uint8Array(await file.arrayBuffer()))
      event(8, 0, 0, 0, 0, 0, 0, false, path)
    } catch (e) { warn(e.message) }
    canvas.focus()
  }
  return {
    imports: {
      capture(value) {
        locked = !!value
        if (locked) lock()
        else if (document.pointerLockElement === canvas) document.exitPointerLock()
      },
      chooseFile() { select.value = ''; select.click() },
      copy(p, n) {
        if (!navigator.clipboard?.writeText) return false
        navigator.clipboard.writeText(files.string(p, n)).catch(() => warn('Clipboard access is blocked.'))
        return true
      },
    },
    disable() { inactive = true; if (document.pointerLockElement === canvas) document.exitPointerLock() },
    connect(game, sound) {
      engine = game
      speakers = sound
      select.onchange = () => importFile(select.files[0])
      canvas.addEventListener('keydown', e => key(e, true))
      canvas.addEventListener('keyup', e => key(e, false))
      canvas.addEventListener('paste', e => {
        if (!engine.typing()) return
        e.preventDefault()
        event(7, 0, 0, 0, 0, 0, 0, false, e.clipboardData.getData('text'))
      })
      canvas.addEventListener('pointermove', e => pointer(e, 2))
      canvas.addEventListener('pointerdown', e => pointer(e, 3))
      canvas.addEventListener('pointerup', e => pointer(e, 4))
      canvas.addEventListener('pointercancel', blur)
      canvas.addEventListener('contextmenu', e => e.preventDefault())
      canvas.addEventListener('wheel', e => {
        e.preventDefault()
        const delta = e.deltaMode === 0 ? e.deltaY / 100 : e.deltaY
        event(5, 0, mods(e), 0, Math.max(-3, Math.min(3, -delta)))
      }, { passive: false })
      canvas.addEventListener('dragover', e => e.preventDefault())
      canvas.addEventListener('drop', e => { e.preventDefault(); importFile(e.dataTransfer.files[0]) })
      window.addEventListener('blur', blur)
      document.addEventListener('visibilitychange', blur)
      document.addEventListener('pointerlockerror', unlocked)
      document.addEventListener('pointerlockchange', () => {
        if (document.pointerLockElement === canvas) { freeLook = false; return }
        if (!locked) return
        blur()
        // Browsers consume Escape when releasing the pointer. The game
        // should still pause unless its own handler already saw that key.
        if (!document.hidden && performance.now() - lastEscape > 250) {
          event(1, 27)
          event(0, 27)
        }
      })
      canvas.focus()
    },
  }
}
