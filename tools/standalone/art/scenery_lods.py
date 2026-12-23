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


SHEET_DEPTH = 0.3
FENCE_PIECES = ("basic_post", "tall_post", "basic_panel", "tall_panel")


def sheet(positions, normals, order):
    """A panel's distance level: of two opposite faces of a rail, brace or
    footing at most `SHEET_DEPTH` apart, keep the one facing up (or +Z) and
    drop the other, with the end caps. Model shaders draw both sides
    (`cull_disabled`), so the kept face also stands in for the far side.
    Returns the kept triangles and the farthest pair dropped, in meters."""
    tri = positions[order]
    n = normals[order].mean(axis=1)
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    caps = np.abs(n[:, 0]) > 0.99
    # Group triangles into flat faces by normal and plane offset.
    keys = np.round(np.column_stack((n, np.einsum("ij,ij->i", n, tri[:, 0]))), 2)
    faces = {}
    for i, key in enumerate(map(tuple, keys)):
        if not caps[i]:
            faces.setdefault(key, []).append(i)
    boxes = {key: (tri[ids].reshape(-1, 3).min(0), tri[ids].reshape(-1, 3).max(0)) for key, ids in faces.items()}
    drop = np.array(caps)
    reached = 0.0
    for key, ids in faces.items():
        normal = np.array(key[:3])
        # Drop the face that looks down, or away along -Z when level.
        if normal[1] > 0.05 or (abs(normal[1]) <= 0.05 and normal[2] > -0.99):
            continue
        lo, hi = boxes[key]
        for other, (olo, ohi) in boxes.items():
            if np.dot(np.array(other[:3]), normal) > -0.99:
                continue
            depth = key[3] + other[3]
            if not 0 < depth <= SHEET_DEPTH:
                continue
            if np.all(lo <= ohi + SHEET_DEPTH) and np.all(olo <= hi + SHEET_DEPTH):
                drop[ids] = True
                reached = max(reached, depth)
                break
    return order[~drop], reached


def shaft(positions, order, tolerance):
    """A post's distance level: the largest part (its shaft) and any part
    larger than `tolerance` meters every way. Collars and bolt heads wrapped
    close around the shaft go. Returns the kept triangles and the error in
    meters: the size of the largest dropped part (a collar's color band
    shows as long as it is tall on screen), or how far it stood out."""
    tri = order.reshape(-1, 3)
    # Join triangles that share a position, whatever their normals or UVs.
    _, weld = np.unique(np.round(positions, 4), axis=0, return_inverse=True)
    weld = weld.ravel()
    parent = np.arange(weld.max() + 1)

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for a, b, c in weld[tri]:
        ra, rb, rc = root(a), root(b), root(c)
        parent[rb] = ra
        parent[root(rc)] = ra
    part = np.array([root(weld[t[0]]) for t in tri])
    boxes = {}
    for key in np.unique(part):
        points = positions[tri[part == key].ravel()]
        boxes[key] = (points.min(0), points.max(0))
    main = max(boxes, key=lambda k: np.prod(boxes[k][1] - boxes[k][0] + 1e-3))
    lo, hi = boxes[main]
    keep = np.zeros(len(tri), bool)
    reached = 0.0
    for key, (plo, phi) in boxes.items():
        out = max(np.max(lo - plo), np.max(phi - hi), 0.0)
        size = float(np.min(phi - plo))
        if key == main or max(out, size) > tolerance:
            keep |= part == key
        else:
            reached = max(reached, out, size)
    return tri[keep].ravel(), reached


def bake(blob, error_m, *, person=False, far=False, panel=False, post=False, skin_target=None, measured=False, target=None, uv_weight=None, gait=False):
    """With `measured`, the payload records twice the error the simplifier
    reached instead of the `error_m` budget it was given. The near and far
    dinosaur budgets sit about twice above what they reach, so every level
    switches in with the same margin. `panel` with `measured` bakes a panel's
    `sheet`, and `post` a post's `shaft`, recording the depth they flattened
    or the parts they dropped. `target` sets the triangle count of each
    simplified surface. `gait` keeps livestock's leg and head weights with
    the shape. A dinosaur keeps its texture seams whole unless
    `uv_weight` says what crossing one costs."""
    budget = error_m
    meta, binary = models.glb(blob)
    reached = []
    flattened = 0.0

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
            order = simplify(positions, normals, uv, order, skin_target, max_error=error_m, skin=skin, reached=reached,
                             keep_seams=uv_weight is None, uv_weight=uv_weight or 0.12)
            if not np.array_equal(active, np.any(skin[order.ravel()] > 0, axis=0)):
                raise ValueError("Missing bone influence in reduced dinosaur")
        elif post and len(order) >= 36 and material.get("alphaMode", "OPAQUE") == "OPAQUE":
            order, out = shaft(positions, order.ravel(), error_m)
            flattened = max(flattened, out)
        elif panel and measured and material.get("alphaMode", "OPAQUE") == "OPAQUE":
            normals = read(attributes["NORMAL"], "VEC3")
            order, depth = sheet(positions, normals, order)
            flattened = max(flattened, depth)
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
            rig = read(attributes["TEXCOORD_1"], "VEC2") if person or gait else None
            goal = target or max(12, len(order) // (20 if far else 5))
            order = simplify(positions, normals, uv, order, goal, max_error=error_m,
                             rig=rig, prune_small=far, reached=reached)
            if person and set(np.floor(rig[order.ravel(), 0])) != set(np.floor(rig[:, 0])):
                raise ValueError("Missing limb in distant crowd mesh")
        if not len(order) or order.max() >= len(positions) or base + len(positions) > 65536:
            raise ValueError("Invalid distant surface or model too large for 16-bit indices")
        counts.append(order.size)
        indices.append((order.astype("<u4") + base).astype("<u2").tobytes())
        base += len(positions)
    if measured:
        if skin_target is not None and len(reached) != 1:
            raise ValueError("Expected one measured dinosaur surface")
        # A flattened sheet's depth is its whole error, not an estimate.
        error_m = max(2 * max(reached, default=0.0), flattened)
        if not 0 < error_m <= 2 * budget:
            raise ValueError("Expected a measured surface within the budget")
    payload = hashlib.sha256(blob).digest() + struct.pack(f"<f{len(counts)}I", error_m, *counts) + b"".join(indices)
    return payload, original, sum(counts) // 3


# How far, in meters, each lighter level of a low plant stands off the full one.
PLANT_ERRORS = (0.03, 0.08)


def plant_levels(blob):
    """The payloads of the index lists that plants.py left in the mesh's extras."""
    meta, binary = models.glb(blob)
    mesh, = meta["meshes"]
    for index, error in zip(mesh["extras"]["levels"], PLANT_ERRORS, strict=True):
        accessor = meta["accessors"][index]
        view = meta["bufferViews"][accessor["bufferView"]]
        dtype = {5123: "<u2", 5125: "<u4"}[accessor["componentType"]]
        order = np.frombuffer(binary, dtype, accessor["count"], view.get("byteOffset", 0) + accessor.get("byteOffset", 0))
        yield hashlib.sha256(blob).digest() + struct.pack("<fI", error, order.size) + order.astype("<u2").tobytes()


def build(park, check):
    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp) / "lods"
        sources = sorted((models.ART / "buildings").glob("*.glb"))
        sources += [models.ART / "environment" / f"{kind}_post.glb" for kind in ("basic", "tall")]
        sources += sorted((models.ART / "people").glob("*.glb"))
        errors = {"buildings": 0.08, "environment": 0.04, "people": 0.055}
        # Leave animated gates and plant sheets alone. Vehicle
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
            if path.stem in FENCE_PIECES:
                # Coarser again past about 100 m on Medium, by projected
                # error: a post's bare shaft, a panel's rails as sheets.
                far2, _, _ = bake(blob, 0.25, far=True, panel=path.stem.endswith("_panel"),
                                  post=path.stem.endswith("_post"), measured=True)
                dest = stage / "far2" / group / path.stem
                dest.parent.mkdir(exist_ok=True, parents=True)
                dest.write_bytes(far2)
                distant += 1
            if reduced == full:
                continue
            dest = stage / group / path.stem
            dest.parent.mkdir(exist_ok=True, parents=True)
            dest.write_bytes(payload)
            before += full
            after += reduced
            written += 1
        # plants.py builds each low plant's lighter levels with the leaves, as
        # whole sprays of fewer, larger cards. Here they only change files.
        for path in sorted((models.ART / "environment").glob("plant_*.glb")):
            files = {}
            models.add_model(files, "environment", path)
            blob = files[f"environment/{path.name}"]
            for prefix, payload in zip(("", "far"), plant_levels(blob), strict=True):
                dest = stage / prefix / "environment" / path.stem
                dest.parent.mkdir(exist_ok=True, parents=True)
                dest.write_bytes(payload)
        # A park can hold hundreds of goats and pigs, most of them small on
        # screen. They follow the dinosaurs' rule: the error each reaches
        # says how far away it may stand in.
        for kind in ("goat", "pig"):
            files = {}
            models.add_model(files, "environment", models.ART / "environment" / f"{kind}.glb")
            for prefix, target in (("", 2400), ("far", 900), ("far2", 320)):
                payload, full, reduced = bake(files[f"environment/{kind}.glb"], 0.05, target=target, gait=True, measured=True)
                dest = stage / prefix / "environment" / kind
                dest.parent.mkdir(exist_ok=True, parents=True)
                dest.write_bytes(payload)
                error = struct.unpack_from("<f", payload, 32)[0]
                print(f"{kind} {target} target, {full} -> {reduced} triangles, {error * 100:.1f} cm")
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
            # They are too coarse to keep every texture seam. The weights
            # hold most of them, at little cost to the outline.
            levels = (("", 8000, 0.0013, None), ("far", far_target, 0.0025, None),
                      ("far2", far_target // 3, 0.05, 2), ("far3", far_target // 8, 0.05, 0.5))
            for prefix, target, fraction, uv_weight in levels:
                payload, full, reduced = bake(blob, span * fraction, skin_target=target,
                                              measured=uv_weight is not None, uv_weight=uv_weight)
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
