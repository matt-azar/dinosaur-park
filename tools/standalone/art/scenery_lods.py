#!/usr/bin/env python3
"""Bake secondary index buffers for the desktop and web model batches."""

import argparse
import hashlib
from pathlib import Path
import struct
import sys
import tempfile

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "data"))
sys.path.insert(0, str(ROOT / "tools" / "environment"))
import models
from simplify import simplify

TARGET = ROOT / "data" / "scenery.dpz"


def bake(blob, error_m, *, person=False):
    meta, binary = models.glb(blob)

    def read(index, shape):
        accessor = meta["accessors"][index]
        view = meta["bufferViews"][accessor["bufferView"]]
        dtype = np.dtype({5126: "<f4", 5123: "<u2", 5125: "<u4"}[accessor["componentType"]])
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[shape]
        stride = width * dtype.itemsize
        if accessor["type"] != shape or view.get("byteStride", stride) != stride:
            raise ValueError("Expected packed GLB attributes")
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        return np.frombuffer(binary, dtype, accessor["count"] * width, offset).reshape(-1, width)

    # The viewer concatenates each primitive's vertices in source order.
    # Retain one range per material, including unchanged glass and small parts.
    mesh, = meta["meshes"]
    counts = []
    indices = []
    base = original = 0
    for part in mesh["primitives"]:
        attributes = part["attributes"]
        positions = read(attributes["POSITION"], "VEC3")
        order = read(part["indices"], "SCALAR").reshape(-1, 3)
        original += len(order)
        material = meta["materials"][part["material"]]
        if len(order) >= 200 and material.get("alphaMode", "OPAQUE") == "OPAQUE":
            normals = read(attributes["NORMAL"], "VEC3")
            uv = read(attributes["TEXCOORD_0"], "VEC2")
            rig = read(attributes["TEXCOORD_1"], "VEC2") if person else None
            order = simplify(positions, normals, uv, order, len(order) // 5, max_error=error_m, rig=rig)
            if person and set(np.floor(rig[order.ravel(), 0])) != set(np.floor(rig[:, 0])):
                raise ValueError("Missing limb in distant crowd mesh")
        if not len(order) or order.max() >= len(positions) or base + len(positions) > 65536:
            raise ValueError("Invalid distant surface or model too large for 16-bit indices")
        counts.append(order.size)
        indices.append((order.astype("<u4") + base).astype("<u2").tobytes())
        base += len(positions)
    payload = hashlib.sha256(blob).digest() + struct.pack(f"<f{len(counts)}I", error_m, *counts) + b"".join(indices)
    return payload, original, sum(counts) // 3


def build(park, check):
    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp) / "lods"
        sources = sorted((models.ART / "buildings").glob("*.glb"))
        sources += [models.ART / "environment" / f"{kind}_post.glb" for kind in ("basic", "tall")]
        sources += sorted((models.ART / "people").glob("*.glb"))
        errors = {"buildings": 0.08, "environment": 0.04, "people": 0.055}
        before = after = written = 0
        for path in sources:
            group = path.parent.name
            files = {}
            models.add_model(files, group, path)
            payload, full, reduced = bake(files[f"{group}/{path.name}"], errors[group], person=group == "people")
            if reduced * 4 >= full * 3:
                continue
            dest = stage / group / path.stem
            dest.parent.mkdir(exist_ok=True, parents=True)
            dest.write_bytes(payload)
            before += full
            after += reduced
            written += 1
        bundle = Path(tmp) / TARGET.name
        models.pack(stage, bundle, park)
        if check:
            if bundle.read_bytes() != TARGET.read_bytes():
                raise ValueError("Rebuild data/scenery.dpz")
        else:
            TARGET.write_bytes(bundle.read_bytes())
        print(f"{written} scenery models, {before} -> {after} triangles")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--park", default=str(ROOT / "tools" / "run.sh"))
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    build(args.park, args.check)
