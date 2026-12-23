"""Cut a Poly Haven glTF scan down to a game prop and write it as a GLB.

    MESHOPT_LIBRARY=... uv run --with numpy --with pillow python tools/polyhaven/convert.py \
        SRC.gltf OUT.glb --triangles 500 --extent 1.0 [--axis x] [--sink 0.1] [--color 1024] [--normal 512] [--mesh 0]

Poly Haven models are CC0 (https://polyhaven.com/license). The source is a
model's "gltf" download at 2k. The tool keeps the scan's UVs, bakes the
ambient occlusion (the ARM map's red channel) into the color, writes the
color and the OpenGL-convention normal map beside the GLB as PNGs, scales the
model so its longest horizontal side (or --axis) is --extent meters, centers
it on X and Z and sinks the base by --sink of its height. See
docs/handoffs/polyhaven-trial.md.
"""

import argparse
import json
import os
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "environment"))
from simplify import simplify  # noqa: E402

TYPES = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def accessor(gltf, buffers, index):
    a = gltf["accessors"][index]
    view = gltf["bufferViews"][a["bufferView"]]
    data = buffers[view["buffer"]]
    start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
    width = WIDTH[a["type"]]
    dtype = np.dtype(TYPES[a["componentType"]])
    stride = view.get("byteStride", 0) or width * dtype.itemsize
    raw = np.frombuffer(data, np.uint8, count=stride * (a["count"] - 1) + width * dtype.itemsize, offset=start)
    rows = np.lib.stride_tricks.as_strided(raw, (a["count"], width * dtype.itemsize), (stride, 1))
    out = rows.copy().view(dtype).reshape(a["count"], width)
    if a.get("normalized"):
        out = out.astype(np.float32) / np.iinfo(dtype).max
    return out.astype(np.float32) if a["componentType"] == 5126 or a.get("normalized") else out


def load(path, mesh=0):
    gltf = json.load(open(path))
    base = os.path.dirname(path)
    buffers = [open(os.path.join(base, b["uri"]), "rb").read() for b in gltf["buffers"]]
    prim = gltf["meshes"][mesh]["primitives"][0]
    attr = prim["attributes"]
    pos = accessor(gltf, buffers, attr["POSITION"])
    nrm = accessor(gltf, buffers, attr["NORMAL"])
    uv = accessor(gltf, buffers, attr["TEXCOORD_0"])
    idx = accessor(gltf, buffers, prim["indices"]).ravel().astype(np.uint32)
    mat = gltf["materials"][prim["material"]]
    image = lambda tex: os.path.join(base, gltf["images"][gltf["textures"][tex["index"]]["source"]]["uri"])
    pbr = mat["pbrMetallicRoughness"]
    return pos, nrm, uv, idx, image(pbr["baseColorTexture"]), image(mat["normalTexture"]), image(pbr["metallicRoughnessTexture"])


def pile(path, layout):
    """Meshes of one set laid on the ground side by side, long axis along Z
    before the turn. They share the set's one texture."""
    out, first = [], 0
    for item in layout.split("/"):
        mesh, at = item.split(":")
        x, z, turn, roll = [float(v) for v in (at + ",0").split(",")][:4]
        pos, nrm, uv, idx, *maps = load(path, int(mesh))
        c, s, cr, sr = np.cos(turn), np.sin(turn), np.cos(roll), np.sin(roll)
        move = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ np.array([[cr, -sr, 0], [sr, cr, 0], [0, 0, 1]])
        pos = pos @ move.T
        pos = pos - np.array([0, pos[:, 1].min(), 0]) + np.array([x, 0, z])
        out.append((pos, nrm @ move.T, uv, idx + first))
        first += len(pos)
    return (*(np.concatenate([row[k] for row in out]).astype(np.uint32 if k == 3 else np.float32) for k in range(4)), *maps)


def compact(pos, nrm, uv, idx):
    used, remap = np.unique(idx, return_inverse=True)
    return pos[used], nrm[used], uv[used], remap.astype(np.uint32)


def pad4(b, fill=b"\0"):
    return b + fill * (-len(b) % 4)


def write_glb(path, name, pos, nrm, uv, idx, color_png, normal_png, roughness):
    blobs, views, accessors = [], [], []

    def add(array, target, kind, minmax=False):
        data = np.ascontiguousarray(array).tobytes()
        offset = sum(len(b) for b in blobs)
        blobs.append(pad4(data))
        views.append({"buffer": 0, "byteOffset": offset, "byteLength": len(data), "target": target})
        a = {"bufferView": len(views) - 1, "componentType": 5125 if array.dtype == np.uint32 else 5126,
             "count": len(array) if array.ndim == 2 else array.size, "type": kind}
        if minmax:
            a["min"] = [float(v) for v in array.min(0)]
            a["max"] = [float(v) for v in array.max(0)]
        accessors.append(a)
        return len(accessors) - 1

    p = add(pos.astype(np.float32), 34962, "VEC3", True)
    n = add(nrm.astype(np.float32), 34962, "VEC3")
    t = add(uv.astype(np.float32), 34962, "VEC2")
    i = add(idx.astype(np.uint32), 34963, "SCALAR")
    gltf = {
        "asset": {"version": "2.0", "generator": "tools/polyhaven/convert.py"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": name}],
        "meshes": [{"name": name, "primitives": [{"attributes": {"NORMAL": n, "POSITION": p, "TEXCOORD_0": t}, "indices": i, "material": 0}]}],
        "materials": [{"name": name, "doubleSided": False, "normalTexture": {"index": 1},
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": roughness}}],
        "images": [{"uri": color_png}, {"uri": normal_png}],
        "textures": [{"sampler": 0, "source": 0}, {"sampler": 0, "source": 1}],
        "samplers": [{"wrapS": 33071, "wrapT": 33071}],
        "accessors": accessors,
        "bufferViews": views,
        "buffers": [{"byteLength": sum(len(b) for b in blobs)}],
    }
    js = pad4(json.dumps(gltf, separators=(",", ":")).encode(), b" ")
    bin_ = b"".join(blobs)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(bin_)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(bin_), 0x004E4942) + bin_)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("out")
    ap.add_argument("--triangles", type=int, required=True)
    ap.add_argument("--extent", type=float, default=1.0)
    ap.add_argument("--axis", choices=["x", "z", "xz"], default="xz")
    ap.add_argument("--sink", type=float, default=0.1)
    ap.add_argument("--color", type=int, default=1024)
    ap.add_argument("--normal", type=int, default=512)
    ap.add_argument("--permissive", action="store_true", help="let edges collapse across UV seams to reach the target")
    ap.add_argument("--ao", type=float, default=0.6, help="how much of the scan's occlusion goes into the color")
    ap.add_argument("--gain", type=float, default=1.0, help="what the color is multiplied by, for scans that read black in the game")
    ap.add_argument("--saturation", type=float, default=1.0, help="how much of the color is kept, 0 for gray")
    ap.add_argument("--mesh", type=int, default=0, help="which mesh of a set (rock_moss_set_01 has six rocks)")
    ap.add_argument("--pile", help="lay several meshes of a set together, as MESH:X,Z,TURN[,ROLL]/... in source meters and radians")
    ap.add_argument("--texture", help="name of the color and normal PNGs, so the rocks of one set share them (default: the GLB's name)")
    args = ap.parse_args()

    pos, nrm, uv, idx, color, normal, arm = pile(args.src, args.pile) if args.pile else load(args.src, args.mesh)
    # Some sets ship a plain roughness map in place of the ARM map: no
    # occlusion to bake, and its red channel is the roughness.
    plain = "_arm" not in os.path.basename(arm)
    if plain:
        args.ao = 0
    before = len(idx) // 3
    reached = []
    idx = np.asarray(simplify(pos, nrm, uv, idx, args.triangles, preserve_parts=not args.permissive, reached=reached), np.uint32).ravel()
    pos, nrm, uv, idx = compact(pos, nrm, uv, idx)
    # meshopt keeps the original vertices: recompute nothing, the scan's
    # normals stay smooth and the normal map carries the detail.
    lo, hi = pos.min(0), pos.max(0)
    size = hi - lo
    side = {"x": size[0], "z": size[2], "xz": max(size[0], size[2])}[args.axis]
    scale = args.extent / side
    center = (lo + hi) / 2
    pos = (pos - np.array([center[0], lo[1] + args.sink * size[1], center[2]], np.float32)) * scale

    name = os.path.splitext(os.path.basename(args.out))[0]
    folder = os.path.dirname(args.out)
    maps = args.texture or name
    col = Image.open(color).convert("RGB")
    occ = Image.open(arm).convert("RGB").split()[0]
    c = np.asarray(col, np.float32) * (1 - args.ao + args.ao * np.asarray(occ.resize(col.size), np.float32)[..., None] / 255) * args.gain
    gray = c.mean(axis=2, keepdims=True)
    c = gray + (c - gray) * args.saturation
    Image.fromarray(np.clip(c, 0, 255).astype(np.uint8)).resize((args.color, args.color), Image.LANCZOS).save(os.path.join(folder, maps + ".png"))
    Image.open(normal).convert("RGB").resize((args.normal, args.normal), Image.LANCZOS).save(os.path.join(folder, maps + "_n.png"))
    rough = max(0.8, float(np.asarray(Image.open(arm).convert("RGB").split()[0 if plain else 1], np.float32).mean() / 255))
    write_glb(args.out, name, pos, nrm, uv, idx, maps + ".png", maps + "_n.png", round(rough, 2))
    dims = (pos.max(0) - pos.min(0)).round(3).tolist()
    print(f"{name}: {before} -> {len(idx) // 3} triangles, error {reached[0]:.4f}, {len(pos)} vertices, size {dims} m, roughness {rough:.2f}")


if __name__ == "__main__":
    main()
