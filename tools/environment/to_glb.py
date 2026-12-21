"""Turn a prop fitted by office_props.py into an embedded GLB beside its PNG.

    python3 tools/environment/to_glb.py STAGE NAME [--into assets/standalone/camp] [--double]

Reads STAGE/NAME.json (vertices as x y z nx ny nz u v, triangle indices) and
assets/environment/NAME.jpg, and writes NAME.glb (meters, Y up, +Z forward, the
texture as an external NAME.png) the way the camp props are stored. Then list
NAME in assets/standalone/embedded.json and run `python3 data/models.py rebuild`.
"""
import argparse
import json
import struct
from pathlib import Path

from PIL import Image


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("stage", type=Path)
    ap.add_argument("name")
    ap.add_argument("--into", type=Path, default=Path("assets/standalone/camp"))
    ap.add_argument("--double", action="store_true", help="draw both faces (open shapes)")
    ap.add_argument("--roughness", type=float, default=0.86)
    a = ap.parse_args()
    fit = json.loads((a.stage / (a.name + ".json")).read_text())
    verts = fit["vertices"]
    idx = fit["indices"]
    pos = b"".join(struct.pack("<3f", *v[0:3]) for v in verts)
    nrm = b"".join(struct.pack("<3f", *v[3:6]) for v in verts)
    uv = b"".join(struct.pack("<2f", *v[6:8]) for v in verts)
    ind = struct.pack("<%dI" % len(idx), *idx)
    blob = b""
    views = []
    for data, target in ((pos, 34962), (nrm, 34962), (uv, 34962), (ind, 34963)):
        views.append({"buffer": 0, "byteLength": len(data), "byteOffset": len(blob), "target": target})
        blob += data
    lo = [min(v[i] for v in verts) for i in range(3)]
    hi = [max(v[i] for v in verts) for i in range(3)]
    n = len(verts)
    doc = {
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": n, "max": hi, "min": lo, "type": "VEC3"},
            {"bufferView": 1, "componentType": 5126, "count": n, "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": n, "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125, "count": len(idx), "type": "SCALAR"},
        ],
        "asset": {"generator": "Dinosaur Park", "version": "2.0"},
        "bufferViews": views,
        "buffers": [{"byteLength": len(blob)}],
        "images": [{"uri": a.name + ".png"}],
        "materials": [{"doubleSided": a.double, "extras": {"park_finish": None},
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": a.roughness}}],
        "meshes": [{"name": a.name, "primitives": [{"attributes": {"NORMAL": 1, "POSITION": 0, "TEXCOORD_0": 2}, "indices": 3, "material": 0, "mode": 4}]}],
        "nodes": [{"mesh": 0}],
        "samplers": [{"wrapS": 33071, "wrapT": 33071}],
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "textures": [{"sampler": 0, "source": 0}],
    }
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    blob += b"\0" * (-len(blob) % 4)
    body = struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + blob
    a.into.mkdir(parents=True, exist_ok=True)
    (a.into / (a.name + ".glb")).write_bytes(struct.pack("<III", 0x46546C67, 2, 12 + len(body)) + body)
    Image.open(Path("assets/environment") / (a.name + ".jpg")).convert("RGB").save(a.into / (a.name + ".png"), optimize=True)
    print(f"{a.name}: {n} vertices, {len(idx) // 3} triangles, size {[round(h - l, 3) for h, l in zip(hi, lo)]}")


if __name__ == "__main__":
    main()
