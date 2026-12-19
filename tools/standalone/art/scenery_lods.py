#!/usr/bin/env python3
"""Bake shared rigid and animated index lists."""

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


def bake(blob, error_m, *, person=False, far=False, panel=False, skin_target=None, measured=False):
    """With `measured`, the payload records twice the error the simplifier
    reached instead of the `error_m` budget it was given. The near and far
    dinosaur budgets sit about twice above what they reach, so every level
    switches in with the same margin."""
    meta, binary = models.glb(blob)
    reached = []

    def read(index, shape):
        accessor = meta["accessors"][index]
        view = meta["bufferViews"][accessor["bufferView"]]
        dtype = np.dtype({5126: "<f4", 5121: "u1", 5123: "<u2", 5125: "<u4"}[accessor["componentType"]])
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[shape]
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
        if skin_target is not None:
            if len(mesh["primitives"]) != 1 or material.get("alphaMode", "OPAQUE") != "OPAQUE":
                raise ValueError("Expected one opaque dinosaur surface")
            normals = read(attributes["NORMAL"], "VEC3")
            uv = read(attributes["TEXCOORD_0"], "VEC2")
            joints = read(attributes["JOINTS_0"], "VEC4")
            weights = read(attributes["WEIGHTS_0"], "VEC4")
            skin = np.zeros((len(positions), len(meta["skins"][0]["joints"])), dtype=np.float32)
            np.add.at(skin, (np.arange(len(positions))[:, None], joints), weights)
            active = np.any(skin[order.ravel()] > 0, axis=0)
            order = simplify(positions, normals, uv, order, skin_target, max_error=error_m, skin=skin, reached=reached)
            if not np.array_equal(active, np.any(skin[order.ravel()] > 0, axis=0)):
                raise ValueError("Missing bone influence in reduced dinosaur")
        elif panel and material.get("alphaMode", "OPAQUE") == "OPAQUE":
            # End caps sit inside the posts. Collapsing the other faces
            # can break a whole row of thin horizontal rails at once.
            normals = read(attributes["NORMAL"], "VEC3")
            caps = np.all(np.abs(normals[order, 0]) > 0.99, axis=1)
            if not caps.all():
                order = order[~caps]
        elif len(order) >= (36 if far else 200) and material.get("alphaMode", "OPAQUE") == "OPAQUE":
            normals = read(attributes["NORMAL"], "VEC3")
            uv = read(attributes["TEXCOORD_0"], "VEC2")
            rig = read(attributes["TEXCOORD_1"], "VEC2") if person else None
            target = max(12, len(order) // (20 if far else 5))
            order = simplify(positions, normals, uv, order, target, max_error=error_m,
                             rig=rig, prune_small=far)
            if person and set(np.floor(rig[order.ravel(), 0])) != set(np.floor(rig[:, 0])):
                raise ValueError("Missing limb in distant crowd mesh")
        if not len(order) or order.max() >= len(positions) or base + len(positions) > 65536:
            raise ValueError("Invalid distant surface or model too large for 16-bit indices")
        counts.append(order.size)
        indices.append((order.astype("<u4") + base).astype("<u2").tobytes())
        base += len(positions)
    if measured:
        if len(reached) != 1 or not 0 < reached[0] <= error_m:
            raise ValueError("Expected one measured dinosaur surface")
        error_m = 2 * reached[0]
    payload = hashlib.sha256(blob).digest() + struct.pack(f"<f{len(counts)}I", error_m, *counts) + b"".join(indices)
    return payload, original, sum(counts) // 3


def build(park, check):
    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp) / "lods"
        sources = sorted((models.ART / "buildings").glob("*.glb"))
        sources += [models.ART / "environment" / f"{kind}_post.glb" for kind in ("basic", "tall")]
        sources += sorted((models.ART / "people").glob("*.glb"))
        errors = {"buildings": 0.08, "environment": 0.04, "people": 0.055}
        # Leave animated gates, animals and plant sheets alone. Vehicle
        # bodies reduce per surface, so doors and rotors keep their bones,
        # and the wheel recess only moves vertices the levels still index.
        extras = ("basic_panel", "tall_panel", "bollard")
        vehicles = ("tour", "bus", "ranger", "maintenance", "old_truck", "security_cart",
                    "medic_buggy", "helicopter", "balloon")
        sources += [models.ART / "environment" / f"{name}.glb" for name in extras + vehicles]
        # Thin raised structures lose their continuous supports under
        # aggressive simplification. Preserve painted landing circles too.
        keep_secondary = {"helipad", "balloon_field", "viewing_platform", "viewing_tower", "camp_tower"}
        before = after = written = distant = 0
        for path in sources:
            group = path.parent.name
            files = {}
            models.add_model(files, group, path)
            blob = files[f"{group}/{path.name}"]
            payload, full, reduced = bake(blob, errors[group], person=group == "people")
            if (group == "environment" and path.stem in extras) or reduced * 4 >= full * 3:
                reduced = full
            if group != "people" and path.stem not in keep_secondary:
                error = 0.18 if group == "buildings" else 0.11
                far, _, count = bake(blob, error, far=True, panel=path.stem.endswith("_panel"))
                if count * 4 < reduced * 3:
                    dest = stage / "far" / group / path.stem
                    dest.parent.mkdir(exist_ok=True, parents=True)
                    dest.write_bytes(far)
                    distant += 1
            if reduced == full:
                continue
            dest = stage / group / path.stem
            dest.parent.mkdir(exist_ok=True, parents=True)
            dest.write_bytes(payload)
            before += full
            after += reduced
            written += 1
        for path in sorted((models.ASSETS / "models").glob("*.glb")):
            files = {}
            models.add_model(files, "assets/models", path)
            blob = files[f"assets/models/{path.name}"]
            meta, _ = models.glb(blob)
            position = meta["meshes"][0]["primitives"][0]["attributes"]["POSITION"]
            bounds = meta["accessors"][position]
            span = max(hi - lo for lo, hi in zip(bounds["min"], bounds["max"]))
            # Narrow heads, wings and plates need more samples to retain
            # their outline through a stride, even with a low quadric error.
            far_target = {"pterosaur": 6500, "ceratopsian": 4700,
                          "stegosaur": 4200, "raptor": 4200}.get(path.stem, 3600)
            # Two distance levels below the far one, as 0.3.1's imported
            # meshes kept halving. The Godot host picks the coarsest level
            # whose projected error stays under the preset's pixel limit.
            # Their targets bind first, so they record the error reached.
            levels = (("", 8000, 0.0013, False), ("far", far_target, 0.0025, False),
                      ("far2", far_target // 3, 0.05, True), ("far3", far_target // 8, 0.05, True))
            for prefix, target, fraction, measured in levels:
                payload, full, reduced = bake(blob, span * fraction, skin_target=target, measured=measured)
                if reduced >= full:
                    raise ValueError(f"No reduction for {path.name}")
                dest = stage / prefix / "assets/models" / path.stem
                dest.parent.mkdir(exist_ok=True, parents=True)
                dest.write_bytes(payload)
                error = struct.unpack_from("<f", payload, 32)[0]
                print(f"{path.stem} {target} target, {full} -> {reduced} triangles, {error * 100:.1f} cm")
        bundle = Path(tmp) / TARGET.name
        models.pack(stage, bundle, park)
        if check:
            if bundle.read_bytes() != TARGET.read_bytes():
                raise ValueError("Rebuild data/scenery.dpz")
        else:
            TARGET.write_bytes(bundle.read_bytes())
        print(f"{written} secondary meshes, {before} -> {after} triangles, {distant} distant rigid meshes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--park", default=str(ROOT / "tools" / "run.sh"))
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    build(args.park, args.check)
