"""Cut glass panes out of vehicle shells whose windows were painted on.

Matt (2026-12-20): vehicle windows should be see-through. The maintenance
truck, old truck and helicopter came from the generator as closed shells with
the windows painted into their texture. Each window below is a convex outline
seen along one axis of the fitted model (front +Z, up +Y). The part of the
outer skin inside the outline, within a thin slab fitted to that skin, moves
to a glass material like the bus's; the rest of every cut triangle stays
painted. The glass is the bus's (alpha 0.04), so the game draws it in the
glass pass and the cab behind it shows.

    uv run --with numpy python tools/environment/glass_cut.py [NAME ...]

The source GLBs in assets/standalone/environment are edited in place. Run it
on the uncut models only (restore them from git history to change an
outline). Check the result with tools/godot.sh --shots (see
docs/handoffs/vehicle-windows.md).
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np

from cutaways import clip_polygon

ROOT = Path(__file__).resolve().parents[2]
ENV = ROOT / "assets/standalone/environment"

GLASS = {
    "alphaMode": "BLEND",
    "doubleSided": True,
    "pbrMetallicRoughness": {"baseColorFactor": [0.4, 0.55, 0.57, 0.04], "metallicFactor": 0.0, "roughnessFactor": 0.34},
}

# view: the axis looked along and the side of the model the window is on.
# outline: (horizontal, vertical) corners, horizontal = z for side views and
# x for front and back views, vertical = y. mirror: cut the same outline on
# the other side too. slab: half thickness of the skin cut, meters.
WINDOWS = {
    "old_truck": [
        {"view": "+x", "mirror": True, "outline": [(-0.07, 1.93), (0.38, 1.93), (0.50, 1.58), (-0.07, 1.58)]},
        {"view": "+z", "outline": [(-0.68, 1.95), (0.66, 1.95), (0.72, 1.60), (-0.74, 1.60)]},
    ],
    # The canopy is curved: no slab, the outermost facing skin is cut instead.
    "helicopter": [
        {"view": "+x", "mirror": True, "curved": True, "outline": [(-0.78, 1.76), (-0.04, 1.76), (-0.04, 1.32), (-0.78, 1.32)]},
        {"view": "+x", "mirror": True, "curved": True, "outline": [(0.26, 1.76), (0.70, 1.76), (0.84, 1.42), (0.84, 1.30), (0.26, 1.30)]},
        {"view": "+x", "mirror": True, "curved": True, "outline": [(0.92, 1.78), (1.30, 1.76), (1.55, 1.45), (1.60, 1.20), (0.94, 1.18)]},
        {"view": "+z", "curved": True, "outline": [(-0.64, 1.83), (0.64, 1.83), (0.66, 1.24), (-0.64, 1.24)]},
    ],
    "maintenance": [
        {"view": "+x", "mirror": True, "outline": [(0.25, 2.05), (0.71, 2.05), (0.80, 1.61), (0.25, 1.60)]},
        {"view": "+z", "outline": [(-0.66, 2.13), (0.70, 2.13), (0.70, 1.71), (-0.66, 1.71)]},
    ],
}

COMPONENTS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
TYPES = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}


def read(path):
    data = path.read_bytes()
    length = struct.unpack("<I", data[12:16])[0]
    doc = json.loads(data[20 : 20 + length])
    blob = data[20 + length + 8 :]

    def accessor(i):
        a = doc["accessors"][i]
        view = doc["bufferViews"][a["bufferView"]]
        n = COMPONENTS[a["type"]]
        kind = TYPES[a["componentType"]]
        assert view.get("byteStride", 0) in (0, n * np.dtype(kind).itemsize), "interleaved buffers are not handled"
        offset = view.get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(blob, kind, count=a["count"] * n, offset=offset).reshape(a["count"], n).copy()

    return doc, accessor


def write(path, doc, primitives):
    """primitives: list of (material, {attribute: float array}, indices)."""
    blob = bytearray()
    doc["accessors"], doc["bufferViews"] = [], []

    def add(array, kind, target):
        array = np.ascontiguousarray(array, dtype=kind)
        while len(blob) % 4:
            blob.append(0)
        doc["bufferViews"].append({"buffer": 0, "byteLength": array.nbytes, "byteOffset": len(blob), "target": target})
        blob.extend(array.tobytes())
        flat = array.reshape(len(array), -1)
        entry = {
            "bufferView": len(doc["bufferViews"]) - 1,
            "componentType": 5126 if kind == np.float32 else 5125,
            "count": len(array),
            "type": {1: "SCALAR", 2: "VEC2", 3: "VEC3", 4: "VEC4"}[flat.shape[1]],
        }
        doc["accessors"].append(entry)
        return len(doc["accessors"]) - 1

    out = []
    for material, attributes, indices in primitives:
        ids = {}
        for name, values in attributes.items():
            ids[name] = add(values, np.float32, 34962)
            if name == "POSITION":
                doc["accessors"][-1]["min"] = [float(v) for v in values.min(0)]
                doc["accessors"][-1]["max"] = [float(v) for v in values.max(0)]
        prim = {"attributes": ids, "indices": add(indices.reshape(-1, 1), np.uint32, 34963), "material": material}
        doc["accessors"][prim["indices"]]["type"] = "SCALAR"
        out.append(prim)
    doc["meshes"][0]["primitives"] = out
    while len(blob) % 4:
        blob.append(0)
    doc["buffers"] = [{"byteLength": len(blob)}]
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    body = struct.pack("<I4s", len(text), b"JSON") + text + struct.pack("<I4s", len(blob), b"BIN\0") + bytes(blob)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 12 + len(body)) + body)


def frame(view):
    """Axis looked along, its sign, and the horizontal axis of the outline."""
    axis = "xyz".index(view[1])
    return axis, (1.0 if view[0] == "+" else -1.0), (2 if axis == 0 else 0)


def windows_of(spec):
    for w in spec:
        slab = None if w.get("curved") else w.get("slab", 0.025)
        yield w["view"], w["outline"], slab
        if w.get("mirror"):
            flipped = ("-" if w["view"][0] == "+" else "+") + w["view"][1]
            yield flipped, w["outline"], slab


def edge_planes(axis, h_axis, outline):
    """Half spaces (normal, boundary) whose intersection is the outline's prism."""
    pts = [np.array(p, float) for p in outline]
    center = sum(pts) / len(pts)
    planes = []
    for a, b in zip(pts, pts[1:] + pts[:1]):
        d = b - a
        n2 = np.array([-d[1], d[0]])
        if (center - a) @ n2 < 0:
            n2 = -n2
        n = np.zeros(3)
        n[h_axis], n[1] = n2
        n /= np.linalg.norm(n)
        planes.append((n, float(n[[h_axis, 1]] @ a)))
    return planes


def inside2(p, outline):
    pts = [np.array(q, float) for q in outline]
    center = sum(pts) / len(pts)
    for a, b in zip(pts, pts[1:] + pts[:1]):
        d = b - a
        n2 = np.array([-d[1], d[0]])
        if (center - a) @ n2 < 0:
            n2 = -n2
        if (p - a) @ n2 < 0:
            return False
    return True


def cut(name):
    path = ENV / f"{name}.glb"
    doc, accessor = read(path)
    prims = doc["meshes"][0]["primitives"]
    body = prims[0]
    names = sorted(body["attributes"])
    arrays = {n: accessor(body["attributes"][n]).astype(np.float64) for n in names}
    order = ["POSITION"] + [n for n in names if n != "POSITION"]
    widths = [arrays[n].shape[1] for n in order]
    rows = np.concatenate([arrays[n] for n in order], axis=1)
    tris = accessor(body["indices"]).reshape(-1, 3)
    polys = [[rows[i] for i in t] for t in tris]
    glass = []
    for view, outline, slab in windows_of(WINDOWS[name]):
        axis, sign, h_axis = frame(view)
        edges = edge_planes(axis, h_axis, outline)
        # The outer skin: triangles inside the outline on the window's side,
        # facing out. Fit depth = a + b h + c y over them, area weighted.
        samples = []
        for poly in polys:
            p = np.array([v[:3] for v in poly])
            n = np.cross(p[1] - p[0], p[2] - p[0])
            area = np.linalg.norm(n) / 2
            if area < 1e-6 or n[axis] * sign < 0.5 * np.linalg.norm(n):
                continue
            c = p.mean(0)
            if c[axis] * sign <= 0 or not inside2(np.array([c[h_axis], c[1]]), outline):
                continue
            samples.append((c[h_axis], c[1], c[axis], area))
        s = np.array(samples)
        if slab is None:
            polys, cut_here = skin(polys, axis, sign, h_axis, edges, s)
            glass.extend(cut_here)
            print(f"{name} {view}: {len(cut_here)} pieces of curved skin")
            continue
        # Outermost layer only: drop anything well inside the skin.
        outer = s[:, 2] * sign > np.percentile(s[:, 2] * sign, 60) - 0.08
        s = s[outer]
        A = np.stack([np.ones(len(s)), s[:, 0], s[:, 1]], 1) * np.sqrt(s[:, 3:4])
        a, b, c = np.linalg.lstsq(A, s[:, 2] * np.sqrt(s[:, 3]), rcond=None)[0]
        # depth - b h - c y = a  ->  plane normal along the view axis.
        n = np.zeros(3)
        n[axis], n[h_axis], n[1] = 1.0, -b, -c
        scale = np.linalg.norm(n)
        n, a = n / scale, a / scale
        planes = edges + [(n, a - slab), (-n, -(a + slab))]
        kept = []
        for poly in polys:
            inside = poly
            pieces = []
            for normal, boundary in planes:
                if len(inside) < 3:
                    break
                pieces.append(clip_polygon(inside, (normal, boundary, -1.0)))
                inside = clip_polygon(inside, (normal, boundary, 1.0))
            if len(inside) < 3 or polygon_area(inside) < 1e-7:
                kept.append(poly)
                continue
            glass.append(inside)
            kept.extend(p for p in pieces if len(p) >= 3 and polygon_area(p) > 1e-9)
        polys = kept
        print(f"{name} {view}: plane depth {a:+.3f} (tilt {b:+.2f} {c:+.2f}) from {len(s)} faces")
    if not glass:
        raise SystemExit(f"{name}: nothing cut")

    def fan(list_of_polys):
        verts, idx = [], []
        for poly in list_of_polys:
            base = len(verts)
            verts.extend(poly)
            for k in range(1, len(poly) - 1):
                idx.append((base, base + k, base + k + 1))
        # Share corners again: untouched triangles keep their original rows.
        v, back = np.unique(np.round(np.array(verts), 6), axis=0, return_inverse=True)
        idx = back.reshape(-1)[np.array(idx)]
        out = {}
        at = 0
        for n, w in zip(order, widths):
            out[n] = v[:, at : at + w]
            at += w
        out["NORMAL"] = out["NORMAL"] / np.maximum(np.linalg.norm(out["NORMAL"], axis=1, keepdims=True), 1e-9)
        return out, idx.astype(np.uint32)

    rest = [(p.get("material"), {n: accessor(i) for n, i in p["attributes"].items()}, accessor(p["indices"])) for p in prims[1:]]
    painted, painted_idx = fan(polys)
    panes, panes_idx = fan(glass)
    doc["materials"].append(GLASS)
    write(path, doc, [(body.get("material"), painted, painted_idx), (len(doc["materials"]) - 1, panes, panes_idx)] + rest)
    print(f"{name}: {len(glass)} glass pieces, {len(panes_idx)} triangles; body {len(tris)} -> {len(painted_idx)} triangles")


def skin(polys, axis, sign, h_axis, edges, samples):
    """Cut a curved pane: every triangle that faces out along the view and
    lies on the outer layer (within 6 cm of the upper quartile of the
    outward faces near it, so a handle or rail standing proud does not
    count) is clipped to the outline's prism."""
    hv = samples[:, :2]
    depth = samples[:, 2] * sign
    kept, glass = [], []
    for poly in polys:
        p = np.array([v[:3] for v in poly])
        n = np.cross(p[1] - p[0], p[2] - p[0])
        c = p.mean(0)
        near = np.hypot(hv[:, 0] - c[h_axis], hv[:, 1] - c[1]) < 0.08
        if n[axis] * sign < 0.25 * np.linalg.norm(n) or not near.any() or c[axis] * sign < np.percentile(depth[near], 75) - 0.06:
            kept.append(poly)
            continue
        inside, pieces = poly, []
        for normal, boundary in edges:
            if len(inside) < 3:
                break
            pieces.append(clip_polygon(inside, (normal, boundary, -1.0)))
            inside = clip_polygon(inside, (normal, boundary, 1.0))
        if len(inside) < 3 or polygon_area(inside) < 1e-7:
            kept.append(poly)
            continue
        glass.append(inside)
        kept.extend(q for q in pieces if len(q) >= 3 and polygon_area(q) > 1e-9)
    return kept, glass


def polygon_area(poly):
    p = np.array([v[:3] for v in poly])
    total = np.zeros(3)
    for k in range(1, len(p) - 1):
        total += np.cross(p[k] - p[0], p[k + 1] - p[0])
    return np.linalg.norm(total) / 2


if __name__ == "__main__":
    for model in sys.argv[1:] or list(WINDOWS):
        cut(model)
