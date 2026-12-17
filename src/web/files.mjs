// A synchronous, single-threaded WASI tree for one game. Only profile files
// cross the IndexedDB boundary. Assets and imports are read-only. The same
// Zig slot code owns validation, backups, names and save envelopes on both
// targets. Each frame publishes all its file changes together.
const enc = new TextEncoder(), dec = new TextDecoder()
const E = { access: 2, badfd: 8, exists: 20, size: 22, invalid: 28, dir: 31, missing: 44, notDir: 54, unsupported: 58 }
const DIR = 3, FILE = 4
const bytes = () => new Uint8Array()
const timestamp = () => BigInt(Date.now()) * 1000000n
const parent = name => name.slice(0, Math.max(0, name.lastIndexOf('/')))
const leaf = name => name.slice(name.lastIndexOf('/') + 1)
const writable = name => name.startsWith('profile/')
const output = name => name.startsWith('profile/exports/')
const transient = name => name.endsWith('.lock') || output(name)
const request = req => new Promise((resolve, reject) => {
  req.onsuccess = () => resolve(req.result)
  req.onerror = () => reject(req.error)
})

export class Profile {
  constructor(failure) {
    this.pending = 0
    this.temporary = false
    this.failure = failure
    this.failed = false
  }
  async load(fs) {
    const open = indexedDB.open('DinosaurPark.Zig', 1)
    open.onupgradeneeded = () => open.result.createObjectStore('files')
    this.db = await request(open)
    this.db.onversionchange = () => this.db.close()
    const source = this.db.transaction('files').objectStore('files')
    const [keys, values] = await Promise.all([request(source.getAllKeys()), request(source.getAll())])
    this.revision = 0
    keys.forEach((key, index) => {
      if (key === 'revision') this.revision = values[index]
      else if (typeof key === 'string' && writable(key) && !transient(key)) {
        if (!(values[index] instanceof Uint8Array)) throw Error('Unreadable profile entry.')
        fs.add(key, values[index])
      }
    })
  }
  commit(changes) {
    if (!changes.size) return
    // A completed write in the in-memory filesystem may still be lost if
    // IndexedDB rejects it. Guard the tab for parks and custom designs,
    // without prompting just because a setting or a score couldn't stick.
    const park = [...changes].some(([name, data]) => data && name.endsWith('.dps'))
    const design = [...changes].some(([name, data]) => data && name.startsWith('profile/designs/'))
    const failed = reason => {
      this.failed = true
      this.temporary ||= park || design
      this.failure(reason, park, design)
    }
    if (!this.db || this.failed) return failed('')
    // Compare within the same write transaction. Two tabs cannot replace
    // each other's snapshots, even when advisory browser locks are absent.
    const before = this.revision++
    try {
      const tx = this.db.transaction('files', 'readwrite')
      const store = tx.objectStore('files')
      this.pending++
      tx.oncomplete = () => { this.pending-- }
      tx.onabort = () => {
        this.pending--
        const reason = tx.error?.name === 'QuotaExceededError' ? 'Browser storage is full.'
          : tx.error ? 'The browser could not finish saving.' : 'Another tab changed your saves.'
        failed(this.failed ? '' : reason)
      }
      const read = store.get('revision')
      read.onsuccess = () => {
        if ((read.result || 0) !== before || this.failed) return tx.abort()
        for (const [name, value] of changes) {
          if (value === null) store.delete(name)
          else store.put(value, name)
        }
        store.put(before + 1, 'revision')
      }
    } catch {
      failed('The browser could not finish saving.')
    }
  }
}

export class Files {
  nodes = new Map()
  fds = new Map()
  dirty = new Set()
  importsPending = new Set()
  next = 5
  ino = 0
  constructor() {
    this.add('', null)
    this.add('profile', null)
    this.fds.set(3, this.nodes.get(''))
    this.fds.set(4, this.nodes.get('profile'))
  }
  add(name, data) {
    if (name && !this.nodes.has(parent(name))) this.add(parent(name), null)
    const node = { name, data, type: data === null ? DIR : FILE, id: ++this.ino, time: timestamp() }
    if (name.startsWith('imports/')) this.importsPending.add(name)
    this.nodes.set(name, node)
    return node
  }
  changed(node) {
    node.time = timestamp()
    this.dirty.add(node.name)
  }
  flush(profile, download) {
    // Drops outside the Load panel may never be opened by the game.
    for (const key of this.importsPending) this.nodes.delete(key)
    this.importsPending.clear()
    if (!this.dirty.size) return
    const changes = new Map()
    for (const name of this.dirty) {
      const file = this.nodes.get(name)
      if (file?.type === DIR) continue
      if (output(name) && file && name.endsWith('.save')) {
        download(leaf(name), file.data)
        this.nodes.delete(name)
      } else if (!transient(name)) changes.set(name, file?.data.slice() ?? null)
    }
    this.dirty.clear()
    profile.commit(changes)
  }
  get data() { return new DataView(this.memory.buffer) }
  array(p, n) { return new Uint8Array(this.memory.buffer, p >>> 0, n >>> 0) }
  string(p, n) { return dec.decode(this.array(p, n)) }
  u32(p, value) { this.data.setUint32(p, value, true) }
  u64(p, value) { this.data.setBigUint64(p, BigInt(value), true) }
  resolve(fd, p, n) {
    const directory = this.fds.get(fd)
    const path = this.string(p, n)
    if (directory?.type !== DIR || !path || path.startsWith('/') || path.includes('\0')) return null
    const steps = path.split('/').filter(v => v && v !== '.')
    if (steps.includes('..')) return null
    return [directory.name, ...steps].filter(Boolean).join('/')
  }
  open(fd, flags, ptr, len, options, base, inherit, fdflags, out) {
    const path = this.resolve(fd, ptr, len)
    if (path === null) return E.access
    let node = this.nodes.get(path)
    if (node && (options & 4)) return E.exists
    if (!node) {
      if (!(options & 1)) return E.missing
      if (!writable(path)) return E.access
      if (this.nodes.get(parent(path))?.type !== DIR) return E.missing
      node = this.add(path, bytes())
      this.changed(node)
    }
    if (options & 8) {
      if (!writable(path)) return E.access
      if (node.type === DIR) return E.dir
      node.data = bytes()
      this.changed(node)
    }
    if (options & 2 && node.type !== DIR) return E.notDir
    const desc = this.next++
    this.fds.set(desc, { node, name: node.name, type: node.type, pos: 0 })
    this.u32(out, desc)
    return 0
  }
  stat(node, p) {
    if (!node) return E.missing
    this.array(p, 64).fill(0)
    this.u64(p, 1)
    this.u64(p + 8, node.id)
    this.data.setUint8(p + 16, node.type)
    this.u64(p + 24, 1)
    this.u64(p + 32, node.data?.length || 0)
    for (const o of [40, 48, 56]) this.u64(p + o, node.time)
    return 0
  }
  node(fd) { const f = this.fds.get(fd); return f?.node ?? f }
  entries(fd, ptr, length, offset, out) {
    const dir = this.node(fd)
    if (dir?.type !== DIR) return E.notDir
    const all = [...this.nodes.values()].filter(v => v.name && parent(v.name) === dir.name)
    let pos = 0
    for (let i = Number(offset); i < all.length; i++) {
      const node = all[i], name = enc.encode(leaf(node.name))
      if (pos + 24 > length) { pos = length; break }
      this.u64(ptr + pos, i + 1)
      this.u64(ptr + pos + 8, node.id)
      this.u32(ptr + pos + 16, name.length)
      this.u32(ptr + pos + 20, node.type)
      pos += 24
      const n = Math.min(length - pos, name.length)
      this.array(ptr + pos, n).set(name.subarray(0, n))
      pos += n
      if (n < name.length) break
    }
    this.u32(out, pos)
    return 0
  }
  resize(fd, length) {
    const node = this.node(fd)
    if (!node || node.type === DIR || !writable(node.name)) return E.access
    if (length < 0 || length > 512 * 1024 * 1024) return E.size
    const array = new Uint8Array(length)
    array.set(node.data.subarray(0, length))
    node.data = array
    this.changed(node)
    return 0
  }
  transfer(fd, iov, count, offset, out, write) {
    const consoleOutput = fd === 1 || fd === 2
    const f = this.fds.get(fd)
    if (!consoleOutput && f?.node?.type !== FILE) return E.badfd
    let pos = Number(offset ?? f?.pos ?? 0)
    let total = 0
    for (let i = 0; i < count; i++) {
      const p = this.data.getUint32(iov + i * 8, true)
      const size = this.data.getUint32(iov + i * 8 + 4, true)
      let n = size
      if (consoleOutput) {
        if (write) console.debug(this.string(p, n))
      } else if (write) {
        if (!writable(f.name)) return E.access
        if (pos + n > f.node.data.length) {
          const err = this.resize(fd, pos + n)
          if (err) return err
        }
        f.node.data.set(this.array(p, n), pos)
        this.changed(f.node)
      } else {
        n = Math.max(0, Math.min(size, f.node.data.length - pos))
        this.array(p, n).set(f.node.data.subarray(pos, pos + n))
      }
      pos += n
      total += n
      if (n < size) break
    }
    if (f && offset === null) f.pos = pos
    this.u32(out, total)
    return 0
  }
  move(src, dest, replace) {
    if (!src || !dest || !writable(src) || !writable(dest)) return E.access
    const node = this.nodes.get(src)
    if (!node || !this.nodes.has(parent(dest))) return E.missing
    if (node.type === DIR || this.nodes.get(dest)?.type === DIR) return E.dir
    if (replace) {
      this.nodes.delete(src)
      this.dirty.add(src)
    } else if (this.nodes.has(dest)) return E.exists
    const target = this.add(dest, node.data)
    target.time = node.time
    this.dirty.add(dest)
    return 0
  }
  imports() {
    return {
      random_get: (p, n) => {
        for (let i = 0; i < n; i += 65536) crypto.getRandomValues(this.array(p + i, Math.min(65536, n - i)))
        return 0
      },
      clock_time_get: (id, precision, p) => {
        this.u64(p, id === 0 ? timestamp() : Math.round(performance.now() * 1000000))
        return 0
      },
      clock_res_get: (_, p) => { this.u64(p, 1000000); return 0 },
      poll_oneoff: () => E.unsupported,
      environ_sizes_get: (p, n) => { this.u32(p, 0); this.u32(n, 0); return 0 },
      environ_get: () => 0,
      fd_pread: (...args) => this.transfer(...args, false),
      fd_pwrite: (...args) => this.transfer(...args, true),
      fd_read: (fd, iov, n, out) => this.transfer(fd, iov, n, null, out, false),
      fd_write: (fd, iov, n, out) => this.transfer(fd, iov, n, null, out, true),
      fd_close: fd => {
        const f = this.fds.get(fd)
        if (fd > 4) this.fds.delete(fd)
        // Release the packed model transfer buffer after Zig owns it.
        if (f?.name === 'models.dpk') this.nodes.delete(f.name)
        return 0
      },
      fd_seek: (fd, delta, from, out) => {
        const f = this.fds.get(fd)
        if (!f || f.type !== FILE) return E.badfd
        const pos = Number(delta) + (from === 0 ? 0 : from === 1 ? f.pos : f.node.data.length)
        if (!Number.isSafeInteger(pos) || pos < 0) return E.invalid
        this.u64(out, pos)
        f.pos = pos
        return 0
      },
      fd_fdstat_get: (fd, p) => {
        const f = this.node(fd)
        if (!f && fd > 2) return E.badfd
        this.array(p, 24).fill(0)
        this.data.setUint8(p, f?.type ?? 2)
        this.u64(p + 8, (1n << 30n) - 1n)
        this.u64(p + 16, (1n << 30n) - 1n)
        return 0
      },
      fd_filestat_set_size: (fd, length) => this.resize(fd, Number(length)),
      fd_filestat_get: (fd, p) => this.stat(this.node(fd), p),
      fd_filestat_set_times: () => E.unsupported,
      fd_sync: () => 0,
      fd_readdir: (...args) => this.entries(...args),
      path_open: (...args) => this.open(...args),
      path_create_directory: (fd, p, n) => {
        const name = this.resolve(fd, p, n)
        if (!name || !writable(name)) return E.access
        if (this.nodes.has(name)) return E.exists
        if (this.nodes.get(parent(name))?.type !== DIR) return E.missing
        this.add(name, null)
        return 0
      },
      path_remove_directory: () => E.unsupported,
      path_unlink_file: (fd, p, n) => {
        const name = this.resolve(fd, p, n)
        if (!name || !writable(name)) return E.access
        if (!this.nodes.delete(name)) return E.missing
        this.dirty.add(name)
        return 0
      },
      path_filestat_get: (fd, flags, p, n, out) => this.stat(this.nodes.get(this.resolve(fd, p, n)), out),
      path_rename: (fd, p, n, to, q, m) => this.move(this.resolve(fd, p, n), this.resolve(to, q, m), true),
      path_link: (fd, flags, p, n, to, q, m) => this.move(this.resolve(fd, p, n), this.resolve(to, q, m), false),
      path_readlink: () => E.unsupported,
      path_symlink: () => E.unsupported,
    }
  }
}
