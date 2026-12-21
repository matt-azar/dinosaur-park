// Opt-in with tools/standalone/web/play.mjs SITE --saves OUTPUT_DIRECTORY [LARGE.save].
// The harness creates and removes its own browser profile. Never touch an
// existing game's saved parks, browser storage or default Downloads folder.
import { createHash } from 'node:crypto'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { setTimeout as wait } from 'node:timers/promises'

export async function compare({ send, until, titleRow, root, profile, url }) {
  const out = path.resolve(process.argv[4])
  fs.mkdirSync(out, { recursive: true })
  const show = async name => {
    await wait(600)
    const { data } = await send('Page.captureScreenshot')
    fs.writeFileSync(path.join(out, name + '.png'), data, 'base64')
    console.log('SAVE WEB', name)
  }
  const click = async (x, y, modifiers = 0) => {
    const mouse = (type, buttons) => send('Input.dispatchMouseEvent', { type, x, y, buttons, button: 'left', clickCount: 1, modifiers })
    await mouse('mousePressed', 1)
    await mouse('mouseReleased', 0)
  }
  const ready = () => until(`(() => {
    if (document.querySelector('p')?.textContent.includes('stopped.')) throw Error(document.querySelector('p').textContent)
    return document.querySelector('canvas[aria-busy=false]') && document.querySelector('main').hidden
  })()`)
  const keys = async name => {
    for (const type of ['rawKeyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: name, code: name })
  }
  const select = async file => {
    const { root: doc } = await send('DOM.getDocument')
    const { nodeId } = await send('DOM.querySelector', { nodeId: doc.nodeId, selector: 'input[type=file]' })
    await send('DOM.setFileInputFiles', { nodeId, files: [file] })
  }
  const drop = async file => {
    const data = { items: [], files: [file], dragOperationsMask: 1 }
    for (const type of ['dragEnter', 'dragOver', 'drop']) {
      await send('Input.dispatchDragEvent', { type, x: 480, y: 310, data })
    }
  }
  // Observe committed records only. A comparison never writes a game record
  // or constructs its own slot header. Changing the on-disk format should fail here.
  const rows = `new Promise((resolve, reject) => {
    const req = indexedDB.open('DinosaurPark.Zig')
    req.onerror = () => reject(req.error)
    req.onsuccess = () => {
      const db = req.result
      const table = db.transaction('files').objectStore('files')
      const keys = table.getAllKeys()
      const values = table.getAll()
      values.onsuccess = () => {
        const rows = []
        keys.result.forEach((key, index) => {
          if (!key.endsWith('.dps')) return
          const v = values.result[index]
          const text = new TextDecoder()
          const header = text.decode(v.slice(0,8))
          const bytes = new DataView(v.buffer, v.byteOffset, v.byteLength)
          rows.push({
            header, name: text.decode(v.slice(102, 102 + v[101])), kind: v[100],
            seed: bytes.getBigUint64(64, true).toString(), tick: bytes.getBigUint64(56, true).toString(),
            cells: bytes.getUint32(84, true), guests: bytes.getUint32(88, true), animals: bytes.getUint32(92, true)
          })
        })
        resolve(rows)
      }
      values.onerror = () => reject(values.error)
      db.close()
    }
  })`
  const inspect = async count => {
    await until(`${rows}.then(rows => rows.length === ${count})`)
    const value = await send('Runtime.evaluate', { expression: rows, awaitPromise: true, returnByValue: true })
    const records = value.result.value
    console.log('SAVE WEB slots', JSON.stringify(records))
    assert.equal(records.length, count)
    return records
  }
  const download = path.join(profile, 'transfer')
  fs.mkdirSync(download)
  const transfer = async folder => {
    await send('Page.setDownloadBehavior', { behavior: 'allow', downloadPath: folder })
    await click(900, 220)
    const dest = path.join(folder, 'starter.dinopark.save')
    const deadline = Date.now() + 90000
    while (!fs.existsSync(dest) && Date.now() < deadline) await wait(100)
    const data = fs.readFileSync(dest)
    assert.equal(createHash('sha256').update(data).digest('hex'), original)
    console.log('SAVE WEB download', data.length, original)
    return dest
  }
  const file = path.join(root, 'starter.save')
  const source = fs.readFileSync(file)
  const original = createHash('sha256').update(source).digest('hex')
  const visit = async () => {
    await ready()
    await click(185, titleRow(2, 7))
  }
  const fresh = async () => {
    // Never remove any record outside this server and this disposable browser.
    await send('Page.navigate', { url: 'about:blank' })
    await until(`location.href === 'about:blank'`)
    await send('Storage.clearDataForOrigin', { origin: url, storageTypes: 'indexeddb' })
    await send('Page.navigate', { url: url + '/' })
    await ready()
  }
  const painted = () => until('new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))')
  const showcase = path.join(root, 'showcase.save')
  if (fs.existsSync(showcase)) {
    for (const [park, seed, name] of [[file, '12345', 'staffed'], [showcase, '3', 'showcase']]) {
      const distributed = fs.readFileSync(park)
      await ready()
      const shifted = park === file
      const shift = down => send('Input.dispatchKeyEvent', {
        type: down ? 'rawKeyDown' : 'keyUp', code: 'ShiftLeft', key: 'Shift', modifiers: down ? 8 : 0
      })
      if (shifted) await shift(true)
      await click(185, titleRow(1, 7), shifted ? 8 : 0)
      await painted()
      if (shifted) await shift(false)
      await keys('F5')
      const [quick] = await inspect(1)
      assert.equal(quick.kind, 1)
      assert.equal(quick.seed, seed)
      assert.equal(quick.cells, shifted ? 128 : 192)
      assert.ok(quick.guests > 0 && quick.animals >= (shifted ? 7 : 30))
      assert.deepEqual(fs.readFileSync(park), distributed)
      // SwiftShader can take several seconds per full park frame. Read the
      // canvas at the end of a live refresh, before its buffers are discarded.
      const capture = await send('Runtime.evaluate', {
        expression: `new Promise(resolve => requestAnimationFrame(() => {
          resolve(document.querySelector('canvas').toDataURL('image/png'))
        }))`,
        awaitPromise: true, returnByValue: true
      })
      const png = Buffer.from(capture.result.value.split(',')[1], 'base64')
      assert.ok(png.length > 20000)
      fs.writeFileSync(path.join(out, name + '.png'), png)
      console.log('SAVE WEB', name, png.length)
      await fresh()
    }
  }
  await visit()
  await select(file)
  const [before] = await inspect(1)
  assert.equal(before.name, 'starter')
  assert.equal(before.kind, 0)
  assert.equal(before.cells, 128)
  const imported = await transfer(download)
  await drop(imported)
  const both = await inspect(2)
  assert.deepEqual(both.map(row => row.name).sort(), ['starter', 'starter 2'])
  const wrong = path.join(download, 'renamed.txt')
  fs.writeFileSync(wrong, source)
  await drop(wrong)
  await until(`document.body.innerText.includes('Choose an exported .save park.')`)
  await send('Runtime.evaluate', { expression: "document.querySelector('#notice').click()" })
  if (process.argv[5]) {
    const large = path.resolve(process.argv[5])
    assert.ok(fs.readFileSync(large).readUInt32LE(40) > 192)
    await select(large)
    await show('desktop-only')
  }
  await inspect(2)
  await fresh()
  await visit()
  await inspect(0)
  await drop(imported)
  const [after] = await inspect(1)
  assert.equal(after.name, 'Starter')
  assert.deepEqual({ ...after, name: before.name }, before)
  const home = path.join(profile, 'return')
  fs.mkdirSync(home)
  await transfer(home)
  await send('Page.reload')
  await wait(1000)
  await ready()
  // Offline from here: the locally served application shell has loaded,
  // and the park must open from IndexedDB alone.
  await send('Network.emulateNetworkConditions', { offline: true, latency: 0, downloadThroughput: -1, uploadThroughput: -1 })
  await click(185, titleRow(0, 8))
  // Always allow the first game frame to consume the title click, even
  // on software GL where a single frame may take several seconds.
  await painted()
  await keys('F5')
  await until(`${rows}.then(rows => rows.some(row => row.kind === 1))`)
  const final = await inspect(2)
  const later = final.find(row => row.kind === 1)
  assert.equal(later.seed, before.seed)
  assert.equal(later.cells, before.cells)
  assert.ok(BigInt(later.tick) >= BigInt(before.tick))
  assert.equal(createHash('sha256').update(fs.readFileSync(file)).digest('hex'), original)
  console.log('PASS browser picker, download, duplicate drop, refused extension, clean import and offline resume.')
}
