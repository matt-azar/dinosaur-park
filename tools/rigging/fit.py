"""Fit a generated animal (tools/environment/generate.py, the DINOS) for rig.py.

    python tools/rigging/fit.py STAGE SOURCE_DIR [names...]

Reads STAGE/<name>.glb (about 500,000 triangles, facing +Z as fal's models
come), reduces it to the 40,000 triangles the other species have while keeping
its own UV layout and its color, normal and roughness pictures, scales it to
its length in meters and writes SOURCE_DIR/<Species>.glb, the file rig.py
binds. Needs numpy, scipy, Pillow and meshoptimizer (MESHOPT_LIBRARY, see
tools/environment/README.md). It prints where the feet stand, as rig.FEET wants them.
"""
import argparse
import json
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "environment"))
from rig import read_mesh
from simplify import simplify

# name -> (rig.FILES name, length nose to tail in meters[, the way the source faces])
SPECS = {
    "deinosuchus": ("Deinosuchus", 12.0),   # Matt, 2026-12-10: 40 feet
    "ankylosaurus": ("Ankylosaurus", 7.5),
    # 2026-12-11 (ours): a small runner, and the giant pterosaur, about 5 m tall at the head.
    "thescelosaurus": ("Thescelosaurus", 4.0, "-x"),   # came out facing -X
    "quetzalcoatlus": ("Quetzalcoatlus", 5.2),
}
TRIANGLES = 40000


def fit(stage, out, name):
    species, length = SPECS[name][:2]
    facing = SPECS[name][2] if len(SPECS[name]) > 2 else "+z"
    path = stage / (name + ".glb")
    doc, v, normals, uv, indices, images = read_mesh(path)
    if facing == "-x":  # a quarter turn about Y so the head points to +Z
        v, normals = v[:, [2, 1, 0]] * np.array([1, 1, -1]), normals[:, [2, 1, 0]] * np.array([1, 1, -1])
    tri = simplify(v, normals, uv, indices, TRIANGLES)
    used, inverse = np.unique(tri, return_inverse=True)
    tri = inverse.reshape(-1, 3)
    v, normals, uv = v[used], normals[used], uv[used]
    v = v * (length / np.ptp(v[:, 2]))
    v[:, 1] -= v[:, 1].min()
    v[:, 0] -= (v[:, 0].min() + v[:, 0].max()) / 2
    assert len(v) < 65536, len(v)
    lo, span = v.min(0), np.ptp(v, axis=0)
    low = (v[v[:, 1] < 0.04 * span[1]] - lo) / span
    for side in ("-X", "+X"):
        part = low[(low[:, 0] < 0.5) == (side == "-X")]
        cut = (part[:, 2].min() + part[:, 2].max()) / 2
        for label, legs in (("hind", part[part[:, 2] < cut]), ("front", part[part[:, 2] >= cut])):
            print("  %s %s foot (%.2f, %.2f)" % (side, label, np.median(legs[:, 0]), np.median(legs[:, 2])))
    binary = bytearray()
    views, accessors = [], []

    def add(data, dtype, component, shape, bounds=False):
        a = np.ascontiguousarray(data, dtype=dtype)
        binary.extend(bytes(-len(binary) % 4))
        views.append(dict(buffer=0, byteOffset=len(binary), byteLength=a.nbytes))
        binary.extend(a.tobytes())
        item = dict(bufferView=len(views) - 1, componentType=component, count=len(a), type=shape)
        if bounds:
            item.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        accessors.append(item)
        return len(accessors) - 1

    attrs = dict(POSITION=add(v, "<f4", 5126, "VEC3", True), NORMAL=add(normals, "<f4", 5126, "VEC3"),
        TEXCOORD_0=add(uv, "<f4", 5126, "VEC2"))
    prim = dict(attributes=attrs, indices=add(tri.ravel(), "<u4", 5125, "SCALAR"), material=0)
    pictures = []
    for image, data in zip([i for i in doc["images"] if "bufferView" in i], images):
        binary.extend(bytes(-len(binary) % 4))
        views.append(dict(buffer=0, byteOffset=len(binary), byteLength=len(data)))
        binary.extend(data)
        pictures.append(dict(bufferView=len(views) - 1, mimeType=image.get("mimeType", "image/png")))
    binary.extend(bytes(-len(binary) % 4))
    material = {k: doc["materials"][0][k] for k in ("normalTexture", "pbrMetallicRoughness", "doubleSided") if k in doc["materials"][0]}
    gltf = dict(asset=dict(version="2.0", generator="Dinosaur Park fit.py"), scene=0, scenes=[dict(nodes=[0])],
        nodes=[dict(name=species, mesh=0)], meshes=[dict(primitives=[prim])], materials=[material],
        textures=doc["textures"], images=pictures, buffers=[dict(byteLength=len(binary))], bufferViews=views, accessors=accessors)
    if "samplers" in doc:
        gltf["samplers"] = doc["samplers"]
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    out.mkdir(parents=True, exist_ok=True)
    (out / (species + ".glb")).write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(binary), len(text), b"JSON")
        + text + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    print("%s: %d triangles, %d vertices, %.1f x %.1f x %.1f m" % (species, len(tri), len(v), span[0], span[1], span[2]))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("stage", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("names", nargs="*")
    args = parser.parse_args()
    unknown = sorted(set(args.names) - SPECS.keys())
    if unknown:
        parser.error(f"unknown source names: {', '.join(unknown)} (choose from {', '.join(SPECS)})")
    for name in args.names or SPECS:
        fit(args.stage, args.output, name)
