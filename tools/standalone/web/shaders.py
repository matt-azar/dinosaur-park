"""Compile the desktop shader sources into a browser-readable GLSL ES set."""
import json
from pathlib import Path
import re
import sys

SOURCE = Path(__file__).resolve().parents[3] / "engine" / "viewer" / "shaders"

# ES 3 has no storage buffers. Store each placement or palette texel as four
# unmodified 32-bit words. Keeping the discriminant and joint number as
# integers avoids losing small bit patterns to subnormal float handling.
STORAGE = """
uniform highp usampler2D placementBytes;
uniform highp usampler2D poseBytes;
ivec2 locationOf(uint i) { return ivec2(i & 1023u, i >> 10u); }
vec4 placement(uint i) {
    return uintBitsToFloat(texelFetch(placementBytes, locationOf(i), 0));
}
Placed instanceAt(uint index) {
    uint k = index * 8u;
    return Placed(mat4(placement(k), placement(k+1u), placement(k+2u), placement(k+3u)),
                  placement(k+4u), placement(k+5u), placement(k+6u),
                  texelFetch(placementBytes, locationOf(k+7u), 0));
}
vec4 palette(uint i) {
    return uintBitsToFloat(texelFetch(poseBytes, locationOf(i), 0));
}
mat4 skinAt(uint index) {
    uint k = index * 4u;
    return mat4(palette(k), palette(k+1u), palette(k+2u), palette(k+3u));
}
"""


def once(source, old, new):
    if source.count(old) != 1:
        raise ValueError(f"Shader interface changed near {old!r}")
    return source.replace(old, new)


def convert(name, ground=False):
    src = (SOURCE / name).read_text()
    src = re.sub(r'^#include "([a-z.]+)"', lambda m: (SOURCE / m[1]).read_text(), src, flags=re.M)
    src = re.sub(r'^#extension GL_GOOGLE_include_directive.*', '', src, flags=re.M)
    src = once(src, '#version 450', '''#version 300 es
precision highp float;
precision highp int;
precision highp sampler2D;
precision highp sampler2DShadow;
''' + ('#define RECEIVE_SHADOWS 1' if ground else ''))
    # ES uses linked varying names. Vertex locations remain the desktop ABI.
    stage = 'out' if name.endswith('.vert') else 'in'
    src = re.sub(r'layout\(location\s*=\s*\d+\)\s*(?=(?:flat )?' + stage + ' )', '', src)
    src = re.sub(r'layout\(([^)]*\bset\s*=[^)]*)\)\s*uniform',
                 lambda m: 'layout(std140) uniform' if 'std140' in m[1] else 'uniform', src)
    src = src.replace("uint i=0;", "uint i=0u;")
    src = re.sub(r"(lamps\.count\s*>\s*)0\b", r"\g<1>0u", src)
    if name == 'model.vert':
        src, count = re.subn(r'layout\(std430,.*?readonly buffer Placements [^\n]+\nlayout\(std430,.*?readonly buffer Poses [^\n]+', STORAGE, src)
        if count != 1:
            raise ValueError('Placement storage declaration changed')
        src = once(src, 'items[drawInfo.start + gl_InstanceIndex]', 'instanceAt(drawInfo.start + uint(gl_InstanceID))')
        for axis in 'xyzw':
            src = once(src, f'joints[bone.{axis}]', f'skinAt(bone.{axis})')
    if name in ('park.vert', 'model.vert'):
        # The desktop shaders end in SDL's depth range 0..1. GL clips at -w..w.
        src = once(src, 'void main()', 'void desktopMain()')
        src += '\nvoid main(){desktopMain(); gl_Position.z = gl_Position.z * 2.0 - gl_Position.w;}\n'
    if name == 'post.vert':
        src = src.replace('gl_VertexIndex', 'gl_VertexID')
        src = once(src, 'uv * vec2(2.0, -2.0) + vec2(-1.0, 1.0)', 'uv * 2.0 - 1.0')
    if ground or name == 'model.frag':
        src = once(src, 'vec2(0.5,-0.5) * p.xy', 'vec2(0.5) * p.xy')
    return src


def build():
    entries = {p.name: convert(p.name) for p in sorted(SOURCE.iterdir()) if p.suffix in ('.vert', '.frag')}
    entries['ground.frag'] = convert('park.frag', True)
    return entries


if __name__ == '__main__':
    Path(sys.argv[1]).write_text(json.dumps(build(), separators=(',', ':')))
