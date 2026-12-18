// The same scene geometry and GLSL as the SDL viewer. WebGL2 supplies
// uniform buffers, instancing and texture-backed read-only storage.
export function renderer(canvas, files, shaders) {
  const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, depth: true, powerPreference: 'high-performance' })
  if (!gl) throw new Error('Dinosaur Park needs WebGL 2. Check browser graphics acceleration.')
  const target = gl.TEXTURE_2D
  const textureUnits = {
    hudAtlas: 0, albedoTex: 0, detailTex: 1, ormTex: 2, shadowMap: 3,
    placementBytes: 4, poseBytes: 5, pastureTex: 6, scene: 7, landTex: 8, shoreTex: 9,
  }
  const sizes = { Camera: 176, Lamps: 288, Pasture: 16, Material: 32, Sun: 80, Draw: 16, Options: 16 }
  const blocks = Object.keys(sizes)
  const buffers = {}
  blocks.forEach((name, slot) => {
    const buf = buffers[name] = gl.createBuffer()
    gl.bindBufferBase(gl.UNIFORM_BUFFER, slot, buf)
    gl.bufferData(gl.UNIFORM_BUFFER, sizes[name], gl.DYNAMIC_DRAW)
  })
  const write = (name, data) => {
    gl.bindBuffer(gl.UNIFORM_BUFFER, buffers[name])
    gl.bufferSubData(gl.UNIFORM_BUFFER, 0, data)
  }
  const stages = new Map()
  function stage(name) {
    if (stages.has(name)) return stages.get(name)
    const shader = gl.createShader(name.endsWith('vert') ? gl.VERTEX_SHADER : gl.FRAGMENT_SHADER)
    gl.shaderSource(shader, shaders[name])
    gl.compileShader(shader)
    stages.set(name, shader)
    return shader
  }
  function link(vertex, fragment) {
    const program = gl.createProgram()
    gl.attachShader(program, stage(vertex + '.vert'))
    gl.attachShader(program, stage(fragment + '.frag'))
    gl.linkProgram(program)
    return program
  }
  const programs = {
    park: link('park', 'park'), ground: link('park', 'ground'), model: link('model', 'model'),
    shadow: link('model', 'shadow'), post: link('post', 'post'),
  }
  for (const [name, shader] of stages) {
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(name + ' ' + gl.getShaderInfoLog(shader))
    gl.deleteShader(shader)
  }
  for (const [name, program] of Object.entries(programs)) {
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(name + ' ' + gl.getProgramInfoLog(program))
    gl.useProgram(program)
    for (const [key, slot] of Object.entries(textureUnits)) {
      const location = gl.getUniformLocation(program, key)
      if (location !== null) gl.uniform1i(location, slot)
    }
    for (const block of [...blocks, 'ShadowMaterial']) {
      const index = gl.getUniformBlockIndex(program, block)
      if (index === gl.INVALID_INDEX) continue
      const binding = block === 'ShadowMaterial' ? 'Material' : block
      if (gl.getActiveUniformBlockParameter(program, index, gl.UNIFORM_BLOCK_DATA_SIZE) > sizes[binding])
        throw new Error('Layout mismatch for ' + block)
      gl.uniformBlockBinding(program, index, blocks.indexOf(binding))
    }
  }
  gl.depthFunc(gl.LEQUAL)
  // Glass outputs straight RGB. Lakes, rain and the HUD already
  // multiply their color by coverage, just as in the desktop shaders.
  const blend = source => gl.blendFuncSeparate(source, gl.ONE_MINUS_SRC_ALPHA, gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
  gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1)
  const on = (key, enabled) => enabled ? gl.enable(key) : gl.disable(key)
  const bind = (slot, texture, sampler = null) => {
    gl.activeTexture(gl.TEXTURE0 + slot)
    gl.bindTexture(target, texture)
    gl.bindSampler(slot, sampler)
  }
  const makeTexture = (slot, filter = gl.LINEAR) => {
    const value = gl.createTexture()
    bind(slot, value)
    gl.texParameteri(target, gl.TEXTURE_MIN_FILTER, filter)
    gl.texParameteri(target, gl.TEXTURE_MAG_FILTER, filter)
    gl.texParameteri(target, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE)
    gl.texParameteri(target, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE)
    return value
  }
  const filters = [gl.REPEAT, gl.CLAMP_TO_EDGE].map(mode => {
    const sampler = gl.createSampler()
    gl.samplerParameteri(sampler, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
    gl.samplerParameteri(sampler, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
    gl.samplerParameteri(sampler, gl.TEXTURE_WRAP_S, mode)
    gl.samplerParameteri(sampler, gl.TEXTURE_WRAP_T, mode)
    return sampler
  })
  const atlas = makeTexture(0)
  const shore = makeTexture(9)
  gl.texImage2D(target, 0, gl.RGBA8, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(4))
  const pasture = makeTexture(6)
  gl.texImage2D(target, 0, gl.RG8, 1, 1, 0, gl.RG, gl.UNSIGNED_BYTE, new Uint8Array(2))
  const shadow = makeTexture(3)
  gl.texParameteri(target, gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE)
  gl.texParameteri(target, gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL)
  const shadows = gl.createFramebuffer()
  let side = 0
  function complete() {
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE)
      throw new Error('Incomplete WebGL framebuffer')
  }
  function shadowTarget(n) {
    gl.bindFramebuffer(gl.FRAMEBUFFER, shadows)
    if (n !== side) {
      side = n
      bind(3, shadow)
      gl.texImage2D(target, 0, gl.DEPTH_COMPONENT24, n, n, 0, gl.DEPTH_COMPONENT, gl.UNSIGNED_INT, null)
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, target, shadow, 0)
      gl.drawBuffers([gl.NONE])
      gl.readBuffer(gl.NONE)
      complete()
    }
    gl.viewport(0, 0, n, n)
    gl.depthMask(true)
    gl.clear(gl.DEPTH_BUFFER_BIT)
  }
  const color = makeTexture(7)
  const scene = gl.createFramebuffer(), resolved = gl.createFramebuffer()
  const msColor = gl.createRenderbuffer(), depth = gl.createRenderbuffer()
  const supported = format => gl.getInternalformatParameter(gl.RENDERBUFFER, format, gl.SAMPLES)
  const samples = [...supported(gl.RGBA8)].filter(n => n > 1 && n <= 4 && supported(gl.DEPTH_COMPONENT24).includes(n))
  let width = 0, height = 0, sampleCount = 0, composite = false
  const options = new Uint32Array(4)
  function configure(scale, msaa, glow) {
    const w = Math.max(1, Math.round(gl.drawingBufferWidth * scale))
    const h = Math.max(1, Math.round(gl.drawingBufferHeight * scale))
    // Match the desktop fallback. Use a lower supported count or FXAA
    // instead of forcing a 4x render target when the player chose 2x.
    const count = samples.find(n => n <= 2 * msaa) || 0
    composite = scale !== 1 || !!msaa || !!glow
    if (!composite) return
    options[0] = glow
    options[1] = msaa && !count ? 1 : 0
    write('Options', options)
    if (width === w && height === h && sampleCount === count) return
    width = w
    height = h
    sampleCount = count
    bind(7, color)
    gl.texImage2D(target, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null)
    gl.bindFramebuffer(gl.FRAMEBUFFER, resolved)
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, target, color, 0)
    complete()
    gl.bindFramebuffer(gl.FRAMEBUFFER, scene)
    if (count) {
      gl.bindRenderbuffer(gl.RENDERBUFFER, msColor)
      gl.renderbufferStorageMultisample(gl.RENDERBUFFER, count, gl.RGBA8, w, h)
      gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.RENDERBUFFER, msColor)
    } else gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, target, color, 0)
    gl.bindRenderbuffer(gl.RENDERBUFFER, depth)
    gl.renderbufferStorageMultisample(gl.RENDERBUFFER, count, gl.DEPTH_COMPONENT24, w, h)
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, depth)
    complete()
  }
  function post() {
    if (sampleCount) {
      gl.bindFramebuffer(gl.READ_FRAMEBUFFER, scene)
      gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, resolved)
      gl.blitFramebuffer(0, 0, width, height, 0, 0, width, height, gl.COLOR_BUFFER_BIT, gl.NEAREST)
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null)
    gl.viewport(0, 0, gl.drawingBufferWidth, gl.drawingBufferHeight)
    gl.disable(gl.BLEND)
    gl.disable(gl.DEPTH_TEST)
    gl.useProgram(programs.post)
    gl.drawArrays(gl.TRIANGLES, 0, 3)
  }
  // Keep these shader locations in sync with the declarations in vertex_layout.zig.
  const terrainFormat = { stride: 40, attributes: [[3, 0], [3, 12], [4, 24]] }
  const modelFormat = {
    stride: 80,
    attributes: [[3, 0], [3, 12], [2, 24], [2, 32], [4, 40], [4, 56, gl.UNSIGNED_SHORT], [4, 64]],
  }
  function vertexArray({ stride, attributes }) {
    const vao = gl.createVertexArray(), vertices = gl.createBuffer()
    gl.bindVertexArray(vao)
    gl.bindBuffer(gl.ARRAY_BUFFER, vertices)
    attributes.forEach(([n, off, integerType], i) => {
      gl.enableVertexAttribArray(i)
      if (integerType) gl.vertexAttribIPointer(i, n, integerType, stride, off)
      else gl.vertexAttribPointer(i, n, gl.FLOAT, false, stride, off)
    })
    return { vao, vertices }
  }
  const land = vertexArray(terrainFormat), overlay = vertexArray(terrainFormat)
  const meshes = [null], textures = [null]
  const placements = { value: makeTexture(4, gl.NEAREST), height: 0 }
  const bones = { value: makeTexture(5, gl.NEAREST), height: 0 }
  function storage(slot, image, pointer, length) {
    bind(slot, image.value)
    const rows = Math.floor(length / 1024), last = length % 1024
    if (image.height * 1024 < length || !image.height) {
      image.height = Math.max(1, Math.ceil(length / 1024), image.height * 2)
      gl.texImage2D(target, 0, gl.RGBA32UI, 1024, image.height, 0, gl.RGBA_INTEGER, gl.UNSIGNED_INT, null)
    }
    if (!length) return
    const words = new Uint32Array(files.memory.buffer, pointer, length * 4)
    if (rows) gl.texSubImage2D(target, 0, 0, 0, 1024, rows, gl.RGBA_INTEGER, gl.UNSIGNED_INT, words)
    if (last) gl.texSubImage2D(target, 0, 0, rows, last, 1, gl.RGBA_INTEGER, gl.UNSIGNED_INT, words, rows * 4096)
  }
  const camera = new Float32Array(sizes.Camera / Float32Array.BYTES_PER_ELEMENT)
  const draw = new Uint32Array(4), time = new Float32Array(draw.buffer)
  const turf = new Float32Array(4)
  let started = false, ground = false, withModels = false
  return {
    landPaint(side, p) {
      bind(8, gl.createTexture(), filters[0])
      gl.texImage2D(target, 0, gl.RGBA8, side, side, 0, gl.RGBA, gl.UNSIGNED_BYTE, files.array(p, side * side * 4))
      gl.generateMipmap(target)
    },
    atlasImage(w, h, p, rows, other, ox, oy, oh) {
      bind(0, atlas)
      gl.texStorage2D(target, 3, gl.RGBA8, w, h)
      gl.texSubImage2D(target, 0, 0, 0, w, rows, gl.RGBA, gl.UNSIGNED_BYTE, files.array(p, w * rows * 4))
      gl.texSubImage2D(target, 0, ox, oy, 1024, oh, gl.RGBA, gl.UNSIGNED_BYTE, files.array(other, 1024 * oh * 4))
      gl.generateMipmap(target)
    },
    shoreMap(n, p) {
      bind(9, shore)
      gl.texImage2D(target, 0, gl.RGBA8, n, n, 0, gl.RGBA, gl.UNSIGNED_BYTE, files.array(p, n * n * 4))
    },
    minimap(y, size, pixels) {
      bind(0, atlas)
      gl.texSubImage2D(target, 0, 0, y, size, size, gl.RGBA, gl.UNSIGNED_BYTE, files.array(pixels, size * size * 4))
      gl.generateMipmap(target)
    },
    graze(n, p) {
      bind(6, pasture)
      gl.texImage2D(target, 0, gl.RG8, n, n, 0, gl.RG, gl.UNSIGNED_BYTE, files.array(p, n * n * 2))
    },
    terrain(p, count) {
      gl.bindBuffer(gl.ARRAY_BUFFER, land.vertices)
      gl.bufferData(gl.ARRAY_BUFFER, files.array(p, count * terrainFormat.stride), gl.STATIC_DRAW)
      return !gl.isContextLost()
    },
    createTexture(w, h, p) {
      const tex = makeTexture(0)
      gl.texImage2D(target, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, files.array(p, w * h * 4))
      gl.generateMipmap(target)
      return textures.push(tex) - 1
    },
    createMesh(p, count, ip, n) {
      const mesh = vertexArray(modelFormat)
      gl.bufferData(gl.ARRAY_BUFFER, files.array(p, count * modelFormat.stride), gl.STATIC_DRAW)
      mesh.indices = gl.createBuffer()
      gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, mesh.indices)
      gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, files.array(ip, n * 4), gl.STATIC_DRAW)
      return meshes.push(mesh) - 1
    },
    releaseMesh(id) {
      const mesh = meshes[id]
      gl.deleteBuffer(mesh.indices)
      gl.deleteBuffer(mesh.vertices)
      gl.deleteVertexArray(mesh.vao)
      meshes[id] = null
    },
    startFrame(ptr, grazing, msaa, scale, glow) {
      configure(scale, msaa, glow)
      camera.set(new Float32Array(files.memory.buffer, ptr, camera.length))
      write('Camera', camera)
      write('Lamps', files.array(ptr + sizes.Camera, sizes.Lamps))
      turf[0] = grazing
      write('Pasture', turf)
      gl.enable(gl.DEPTH_TEST)
      gl.depthMask(true)
      started = ground = withModels = false
    },
    prepareModels(light, size, seconds, p, count, joints, n) {
      withModels = true
      storage(4, placements, p, count * 8)
      storage(5, bones, joints, n * 4)
      time[1] = seconds
      write('Sun', files.array(light, 80))
      write('Camera', files.array(light, 64))
      shadowTarget(size)
    },
    modelPass(kind) {
      ground = false
      gl.useProgram(kind === 0 ? programs.shadow : programs.model)
      gl.depthMask(kind !== 2)
      on(gl.BLEND, kind === 2)
      if (kind === 2) blend(gl.SRC_ALPHA)
    },
    drawModel(id, first, count, start, instances, material, a, b, c, clamp) {
      draw[0] = start
      write('Draw', draw)
      write('Material', files.array(material, 32))
      gl.bindVertexArray(meshes[id].vao)
      const filter = filters[clamp]
      bind(0, textures[a], filter)
      bind(1, textures[b], filter)
      bind(2, textures[c], filter)
      gl.drawElementsInstanced(gl.TRIANGLES, count, gl.UNSIGNED_INT, first * 4, instances)
    },
    landscape(first, count) {
      if (!started) {
        started = true
        gl.bindFramebuffer(gl.FRAMEBUFFER, composite ? scene : null)
        gl.viewport(0, 0, composite ? width : gl.drawingBufferWidth, composite ? height : gl.drawingBufferHeight)
        gl.clearColor(camera[20], camera[21], camera[22], 1)
        gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
        write('Camera', camera)
      }
      if (!ground) {
        ground = true
        gl.depthMask(true)
        gl.enable(gl.BLEND)
        blend(gl.ONE)
        gl.useProgram(withModels ? programs.ground : programs.park)
        if (!withModels) bind(0, atlas, filters[1])
        gl.bindVertexArray(land.vao)
      }
      gl.drawArrays(gl.TRIANGLES, first, count)
    },
    endFrame(p, count, hud) {
      gl.bindVertexArray(overlay.vao)
      gl.bindBuffer(gl.ARRAY_BUFFER, overlay.vertices)
      gl.bufferData(gl.ARRAY_BUFFER, files.array(p, count * terrainFormat.stride), gl.STREAM_DRAW)
      gl.depthMask(true)
      gl.enable(gl.BLEND)
      blend(gl.ONE)
      gl.useProgram(programs.park)
      bind(0, atlas, filters[1])
      if (hud) gl.drawArrays(gl.TRIANGLES, 0, hud)
      if (composite) {
        post()
        gl.enable(gl.BLEND)
        gl.useProgram(programs.park)
      }
      if (count > hud) gl.drawArrays(gl.TRIANGLES, hud, count - hud)
      return composite
    },
  }
}
