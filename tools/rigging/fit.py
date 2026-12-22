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
from rig import FEET, FILES, foot_tags, read_mesh
from simplify import simplify

# name -> (rig.FILES name, length nose to tail in meters[, the way the source faces])
SPECS = {
    "deinosuchus": ("Deinosuchus", 12.0),   # Matt, 2026-12-10: 40 feet
    "ankylosaurus": ("Ankylosaurus", 7.5),
    # 2026-12-11 (ours): a small runner, and the giant pterosaur, about 5 m tall at the head.
    "thescelosaurus": ("Thescelosaurus", 4.0, "-x"),   # came out facing -X
    # 2026-12-20: the one model that walks and flies, wings spread, 10 m span.
    "quetzalcoatlus": ("Quetzalcoatlus", 7.12),
    # 2026-12-21 (item-218): hunters whose first models had no mouth or a neck bent aside.
    # Fitted like the models they replace: the raptor before rig.py scales it up.
    "deinonychus": ("Deinonychus", 3.69),
    "allosaurus": ("Allosaurus", 10.26),
    # 2026-12-21 (item-223): the first models, made again. Same lengths, so saves and sizes keep.
    "tyrannosaurus": ("T-rex", 11.373),
    "triceratops": ("Triceratops", 8.81),
    "edmontosaurus": ("Edmontosaurus", 10.95),
    "stegosaurus": ("Stegosaurus", 8.63),
    "brachiosaurus": ("Brachiosaurus", 17.61),
    "spinosaurus": ("Spinosaurus", 13.76, "-x"),
}
TRIANGLES = 40000


def foot_samples(model, v):
    """Group the lowest 4% by nearest authored foot in normalized X,Z.
    Both feet can lie on one side of the bounding box (Deinonychus).
    """
    span = np.ptp(v, axis=0)
    if np.any(span <= 0) or not np.isfinite(span).all():
        raise ValueError(f"{model}: invalid mesh bounds for foot estimates")
    unit = (v - v.min(0)) / span
    low = unit[unit[:, 1] < 0.04][:, [0, 2]]
    nearest = np.linalg.norm(low[:, None] - FEET[model], axis=2).argmin(axis=1)
    for i, (tag, landmark) in enumerate(zip(foot_tags(model), FEET[model], strict=True)):
        samples = low[nearest == i]
        estimate = np.median(samples, axis=0) if len(samples) else None
        yield tag, landmark, len(samples), estimate


def report_feet(model, samples):
    for tag, (x, z), count, estimate in samples:
        result = "WARNING no low vertices" if estimate is None else "(%.3f, %.3f)" % tuple(estimate)
        print(f"  {model} foot_{tag} FEET ({x:.3f}, {z:.3f})  low median {result}  n={count}")


def fit(stage, out, name):
    species, length = SPECS[name][:2]
    facing = SPECS[name][2] if len(SPECS[name]) > 2 else "+z"
    path = stage / (name + ".glb")
    doc, v, normals, uv, indices, images = read_mesh(path)
    if facing == "-x":  # a quarter turn about Y so the head points to +Z
        v, normals = v[:, [2, 1, 0]] * np.array([1, 1, -1]), normals[:, [2, 1, 0]] * np.array([1, 1, -1])
    # Merging across texture seams left shards of unrelated hide in the eyes and frills.
    tri = simplify(v, normals, uv, indices, TRIANGLES, keep_seams=True)
    used, inverse = np.unique(tri, return_inverse=True)
    tri = inverse.reshape(-1, 3)
    v, normals, uv = v[used], normals[used], uv[used]
    v = v * (length / np.ptp(v[:, 2]))
    v[:, 1] -= v[:, 1].min()
    v[:, 0] -= (v[:, 0].min() + v[:, 0].max()) / 2
    assert len(v) < 65536, len(v)
    span = np.ptp(v, axis=0)
    key, = [k for k, source in FILES.items() if source == species]
    report_feet(key, foot_samples(key, v))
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
