// Decode the owned Ogg clips once using the browser's decoder. Present a
// small PCM file per cue to the viewer so both targets share the mixer,
// timing, gain controls and spatial sound observer.
const rate = 44100
function pcm(source) {
  const count = source.length, channels = Math.min(2, source.numberOfChannels)
  const length = count * channels * 2
  const file = new Uint8Array(44 + length)
  const header = new DataView(file.buffer)
  function label(at, s) { for (const ch of s) file[at++] = ch.charCodeAt(0) }
  label(0, 'RIFF')
  header.setUint32(4, length + 36, true)
  label(8, 'WAVEfmt ')
  header.setUint32(16, 16, true)
  header.setUint16(20, 1, true)
  header.setUint16(22, channels, true)
  header.setUint32(24, source.sampleRate, true)
  header.setUint32(28, source.sampleRate * channels * 2, true)
  header.setUint16(32, channels * 2, true)
  header.setUint16(34, 16, true)
  label(36, 'data')
  header.setUint32(40, length, true)
  const samples = new Int16Array(file.buffer, 44)
  for (let ch = 0; ch < channels; ch++) {
    const input = source.getChannelData(ch)
    for (let i = 0; i < count; i++) samples[i * channels + ch] = Math.max(-32768, Math.min(32767, Math.round(input[i] * 32768)))
  }
  return file
}

// An incomplete system codec stack can leave decodeAudioData pending
// forever. Bound only the decoder work, independent of download speed.
async function clip(context, bytes) {
  let timer
  const deadline = new Promise((_, reject) => {
    timer = setTimeout(() => reject(Error('The browser’s Ogg decoder timed out.')), 10000)
  })
  try {
    return await Promise.race([context.decodeAudioData(bytes.buffer), deadline])
  } finally {
    clearTimeout(timer)
  }
}

export async function decode(files, get, cues) {
  const context = new OfflineAudioContext(2, 1, rate)
  const names = [...cues]
  let active = true
  async function run() {
    while (names.length) {
      const name = names.pop()
      const bytes = await get('sounds/' + name + '.ogg')
      if (!active) return
      const buffer = await clip(context, bytes)
      if (!active) return
      files.add('assets/sounds/' + name + '.wav', pcm(buffer))
    }
  }
  try {
    await Promise.all([run(), run()])
  } finally {
    // A failed worker can release the mixer while its sibling still has
    // a fetch or decode in flight. Do not repopulate discarded PCM files.
    active = false
  }
}

export function speakers(engine, warn) {
  let ctx, next = 0, failed = false
  const frames = 2048
  function pump() {
    if (ctx?.state !== 'running' || document.hidden) return
    const now = ctx.currentTime
    if (next < now) next = now + 0.008
    while (next < now + 0.075) {
      const p = engine.audio(frames)
      if (!p) return
      const samples = new Float32Array(engine.memory.buffer, p, frames * 2)
      const out = ctx.createBuffer(2, frames, rate)
      const left = out.getChannelData(0), right = out.getChannelData(1)
      for (let i = 0; i < frames; i++) {
        left[i] = samples[2 * i]
        right[i] = samples[2 * i + 1]
      }
      const source = ctx.createBufferSource()
      source.buffer = out
      source.connect(ctx.destination)
      source.start(next)
      next += frames / rate
    }
  }
  function report() {
    if (!failed) warn('Sound is unavailable. Check the site’s audio permission.')
    failed = true
  }
  function resume() {
    if (failed || ctx?.state === 'running') return
    try {
      ctx ??= new AudioContext({ latencyHint: 'interactive' })
      ctx.resume().then(pump, report)
    } catch { report() }
  }
  const timer = setInterval(pump, 24)
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden && ctx) resume()
    else if (ctx?.state === 'running') ctx.suspend()
  })
  return { resume, stop() { clearInterval(timer); if (ctx) ctx.close() } }
}
