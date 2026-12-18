// Run with node tests/web_renderer.mjs [viewer-sdk]. With a Linux SDL SDK
// and spirv-dis, also check the compiled shaders used by the viewer.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { renderer } from '../src/web/renderer.mjs'

// Record the actual WebGL calls. No browser or graphics device is needed.
const attributes = [], draws = [], uploads = [], storage = [], blocks = [], vertices = []
let current, slot
const gl = new Proxy({
  drawingBufferWidth: 640, drawingBufferHeight: 480, TEXTURE0: 0,
  getShaderParameter: () => true, getProgramParameter: () => true,
  getUniformLocation: () => null, getUniformBlockIndex: () => -1, INVALID_INDEX: -1,
  getInternalformatParameter: () => [], checkFramebufferStatus: () => gl.FRAMEBUFFER_COMPLETE,
  createBuffer: () => ({}),
  bindBufferBase(target, index, buffer) { blocks[index] = current = buffer },
  bindBuffer(target, buffer) { current = buffer },
  bufferData(target, data) {
    if (target === gl.UNIFORM_BUFFER) current.size = data
    else {
      uploads.push([target, data.byteOffset, data.byteLength])
      if (target === gl.ARRAY_BUFFER) vertices.push(data.slice())
    }
  },
  bufferSubData(target, offset, data) {
    assert.equal(offset, 0)
    assert(data.byteLength <= current.size)
    current.bytes = new Uint8Array(data.buffer, data.byteOffset, data.byteLength).slice()
  },
  activeTexture(unit) { slot = unit },
  texSubImage2D(target, level, x, y, width, height, format, type, data) {
    storage.push([slot, width, height, data.byteOffset, data.byteLength, format, type])
  },
  vertexAttribPointer(...args) { attributes.push(['float', ...args]) },
  vertexAttribIPointer(...args) { attributes.push(['integer', ...args]) },
  drawArrays(...args) { draws.push(args) },
  drawElementsInstanced(...args) { draws.push(args) },
}, {
  get(obj, key) {
    if (key in obj) return obj[key]
    return /^[A-Z_0-9]+$/.test(key) ? key : () => {}
  },
})
const buffer = new ArrayBuffer(4096)
const array = (offset, length) => new Uint8Array(buffer, offset, length)
const gpu = renderer({ getContext: () => gl }, { memory: { buffer }, array }, {})
const terrain = [
  ['float', 0, 3, 'FLOAT', false, 40, 0],
  ['float', 1, 3, 'FLOAT', false, 40, 12],
  ['float', 2, 4, 'FLOAT', false, 40, 24],
]
// Distinct sentinel lanes expose a shifted copy or a stale block.
const floats = new Float32Array(buffer)
for (let i = 0; i < floats.length; ++i) floats[i] = i + 0.25
new Uint32Array(buffer, 512, 3).set([0, 1, 2])
for (let i = 0; i < 3; ++i) {
  const offset = 256 + i * 80
  new Float32Array(buffer, offset + 24, 4).set([0.25, 0.5, 0.75, 1])
  new Uint16Array(buffer, offset + 56, 4).set([2, 1, 0, 0])
  new Float32Array(buffer, offset + 64, 4).set([0.75, 0.25, 0, 0])
}
new Uint32Array(buffer, 1200 + 128 + 112, 2).set([1, 0])
assert(gpu.terrain(0, 3))
const mesh = gpu.createMesh(256, 3, 512, 3)
assert.deepEqual(attributes, [...terrain, ...terrain,
  ['float', 0, 3, 'FLOAT', false, 80, 0],
  ['float', 1, 3, 'FLOAT', false, 80, 12],
  ['float', 2, 2, 'FLOAT', false, 80, 24],
  ['float', 3, 2, 'FLOAT', false, 80, 32],
  ['float', 4, 4, 'FLOAT', false, 80, 40],
  ['integer', 5, 4, 'UNSIGNED_SHORT', 80, 56],
  ['float', 6, 4, 'FLOAT', false, 80, 64],
])
assert.deepEqual([...new Float32Array(vertices[1].buffer, 24, 4)], [0.25, 0.5, 0.75, 1])
assert.deepEqual([...new Uint16Array(vertices[1].buffer, 56, 4)], [2, 1, 0, 0])
gpu.startFrame(640, 1, 0, 1, false)
gpu.prepareModels(1104, 16, 7.25, 1200, 2, 1504, 3)
gpu.landscape(0, 3)
gpu.modelPass(1)
gpu.drawModel(mesh, 0, 3, 1, 1, 1712, 0, 0, 0, 0)
gpu.endFrame(1808, 6, 3)
assert.deepEqual(uploads, [
  ['ARRAY_BUFFER', 0, 120], ['ARRAY_BUFFER', 256, 240],
  ['ELEMENT_ARRAY_BUFFER', 512, 12], ['ARRAY_BUFFER', 1808, 240],
])
assert.deepEqual(draws, [
  ['TRIANGLES', 0, 3], ['TRIANGLES', 3, 'UNSIGNED_INT', 0, 1],
  ['TRIANGLES', 0, 3], ['TRIANGLES', 3, 3],
])
assert.deepEqual(storage, [
  [4, 16, 1, 1200, 256, 'RGBA_INTEGER', 'UNSIGNED_INT'],
  [5, 12, 1, 1504, 192, 'RGBA_INTEGER', 'UNSIGNED_INT'],
])
assert.deepEqual(blocks.map(b => b.size), [176, 288, 16, 32, 80, 16, 16])
assert.deepEqual(blocks[0].bytes, array(640, 176))
assert.deepEqual(blocks[1].bytes, array(816, 288))
assert.deepEqual(blocks[3].bytes, array(1712, 32))
assert.deepEqual(blocks[4].bytes, array(1104, 80))
assert.equal(new Uint32Array(blocks[5].bytes.buffer)[0], 1)
assert.equal(new Float32Array(blocks[5].bytes.buffer)[1], 7.25)
console.log('PASS WebGL terrain, HUD, model and uniform uploads')

// Optimized SPIR-V has no field names. Check the equal-width UV inputs
// by name in GLSL, then inspect locations, offsets and strides in the binary.
const shader = readFileSync(new URL('../src/viewer/shaders/model.vert', import.meta.url), 'utf8')
assert.match(shader, /layout\(location = 2\) in vec2 texCoord;/)
assert.match(shader, /layout\(location = 3\) in vec2 rig;/)
if (process.argv[2]) {
  function stage(name, inputs, layouts) {
    const source = execFileSync('spirv-dis', [join(process.argv[2], name + '.spv')], { encoding: 'utf8' })
    const locations = new Map(), actual = [], offsets = new Map()
    for (const [, id, n] of source.matchAll(/OpDecorate (%\w+) Location (\d+)/g)) locations.set(id, Number(n))
    for (const [, id, type] of source.matchAll(/(%\w+) = OpVariable %_ptr_Input_(\w+) Input/g)) {
      if (locations.has(id)) actual[locations.get(id)] = type
    }
    if (inputs) assert.deepEqual(actual, inputs, name)
    for (const [, id, index, value] of source.matchAll(/OpMemberDecorate (%\w+) (\d+) Offset (\d+)/g)) {
      if (!offsets.has(id)) offsets.set(id, [])
      offsets.get(id)[Number(index)] = Number(value)
    }
    for (const expected of layouts) assert([...offsets.values()].some(row => row.join() === expected.join()), name)
    assert.match(source, /MatrixStride 16\b/)
    for (const [, bytes] of source.matchAll(/MatrixStride (\d+)/g)) assert.equal(bytes, '16')
    assert.doesNotMatch(source, /RowMajor/)
    return source
  }
  const camera = [0, 64, 80, 96, 112, 128, 144, 160]
  stage('park_vertex', ['v3float', 'v3float', 'v4float'], [camera])
  const model = stage('model_vertex',
    ['v3float', 'v3float', 'v2float', 'v2float', 'v4float', 'v4uint', 'v4float'],
    [camera, [0, 64, 80, 96, 112], [0, 4, 8]])
  assert.match(model, /ArrayStride 128\b/)
  const shadow = stage('shadow_vertex', null, [camera, [0, 64, 80, 96, 112], [0, 4, 8]])
  for (const vertex of [model, shadow]) assert.match(vertex, /ArrayStride 48\b/)
  assert.doesNotMatch(shadow, /MatrixInverse/)
  stage('model_fragment', null, [[0, 128, 256, 272, 276], [0, 16, 20, 24, 28]])
  console.log('PASS compiled SPIR-V input types, shader block offsets and matrix strides')
}
