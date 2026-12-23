"""Rebuild Poly Haven foliage scans as light game plants.

    MESHOPT_LIBRARY=... uv run --with numpy --with pillow --with scipy python tools/polyhaven/plants.py SOURCES [NAME...]

SOURCES holds one folder per source model with its "gltf" download at 2k and
its opacity map as Alpha.png, as `fetch.py` leaves them. Poly Haven models are CC0
(https://polyhaven.com/license). `convert.py` cuts solid scans. It ruins
foliage, because collapsing edges eats the leaves. Here every leaf (a
connected piece of the scan) becomes a bent card fitted to the leaf it
replaces, cut out by the opacity map, and every stem a three-sided tube.

A plant is a clump of the scan's own pieces (`PLANTS`). The GLB also holds the
index lists of two lighter levels, which use the same vertices plus a few
larger cards. `tools/standalone/art/scenery_lods.py` copies them into
`data/scenery.dpz`. See docs/handoffs/low-plants.md.
"""

import argparse
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

sys.path.insert(0, os.path.dirname(__file__))
from convert import load, pad4  # noqa: E402
from simplify import simplify  # noqa: E402

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "standalone", "environment")
CUTOFF = 0.4
# The scans' shrubs have thin leaves that vanish a few steps away.
FULLER = 1.35
# The game's greens are richer than a photo's.
SATURATION = 1.4


def spread(mesh, count, radius, lean, scale=1.0, first=0.0):
    """`count` copies round a middle, each leaning outward by `lean` radians.
    `mesh` cycles through its list."""
    out = []
    for i in range(count):
        a = first + i * 2.399963
        r = radius * math.sqrt((i + 0.35) / count)
        out.append((mesh[i % len(mesh)], r * math.sin(a), r * math.cos(a), a, lean * r / max(radius, 1e-6), scale * (1 - 0.09 * (i % 3))))
    return out


# name: source, pieces (mesh, x, z, turn, lean, scale), segments along a leaf,
# columns across it, and what the photo color is multiplied by.
PLANTS = {
    "plant_fern": ("fern_02", [(0, 0, 0, 0, 0, 1.35)], 4, 1, (1.35, 1.3, 1.1)),
    "plant_calathea": ("calathea_orbifolia_01", [(0, 0, 0, 0, 0, 1.5), (3, 0.42, 0.28, 1.1, 0, 1.6), (4, -0.4, 0.3, 2.6, 0, 1.6)], 2, 2, (1.45, 1.4, 1.3)),
    "plant_anthurium": ("anthurium_botany_01", [(1, 0, 0, 0, 0, 1.45), (4, 0.4, -0.3, 2.0, 0, 1.3)], 4, 1, (1.55, 1.45, 1.25)),
    "plant_shrub_a": ("shrub_02", [(0, -0.12, 0, 0, 0, 0.95), (3, 0.28, 0.2, 2.2, 0, 0.9)], 1, 2, (0.82, 1.2, 0.9)),
    "plant_shrub_b": ("shrub_03", spread([0, 1, 2, 3], 9, 0.42, 0.35, 1.75), 1, 1, (0.75, 0.98, 0.85)),
    "plant_shrub_c": ("shrub_04", spread([0, 1, 2, 3], 4, 0.2, 0.6, 4.2), 1, 1, (0.85, 1.2, 0.9)),
}
# shrub_04 has its four sprigs side by side in one mesh.
SIDE_BY_SIDE = {"shrub_04": 4}
# Where a source's stems lie in its texture (u, v from the top left).
STEMS = {
    "fern_02": lambda u, v: False,
    "calathea_orbifolia_01": lambda u, v: u > 0.88,
    "anthurium_botany_01": lambda u, v: False,
    "shrub_02": lambda u, v: u < 0.2,
    "shrub_03": lambda u, v: v > 0.93,
    "shrub_04": lambda u, v: u > 0.72,
}


def components(pos, idx):
    """The connected pieces: their vertices, and their triangles over those."""
    t = idx.reshape(-1, 3)
    links = coo_matrix((np.ones(2 * len(t)), (np.r_[t[:, 0], t[:, 1]], np.r_[t[:, 1], t[:, 2]])), shape=(len(pos), len(pos)))
    count, label = connected_components(links, directed=False)
    out = []
    for k in range(count):
        mine = np.flatnonzero(label == k)
        out.append((mine, np.searchsorted(mine, t[label[t[:, 0]] == k]).astype(np.uint32)))
    return out


def rotation(node):
    x, y, z, w = node.get("rotation", (0, 0, 0, 1))
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def pieces(folder, source):
    """Each piece of the scan as a list of (positions, uvs, triangles), one per
    leaf or stem, standing on the origin."""
    path = os.path.join(folder, source, f"{source}.gltf")
    gltf = json.load(open(path))
    maps = None
    out = []
    for node in sorted((n for n in gltf["nodes"] if "mesh" in n), key=lambda n: n["mesh"]):
        pos, _, uv, idx, *maps = load(path, node["mesh"])
        pos = pos @ rotation(node).T
        parts = [(pos[c], uv[c], tri) for c, tri in components(pos, idx)]
        if source in SIDE_BY_SIDE:
            count = SIDE_BY_SIDE[source]
            seeds = np.linspace(pos[:, 0].min(), pos[:, 0].max(), 2 * count + 1)[1::2]
            middle = np.array([p[:, 0].mean() for p, *_ in parts])
            for _ in range(30):
                owner = np.argmin(np.abs(middle[:, None] - seeds[None]), axis=1)
                seeds = np.array([middle[owner == k].mean() for k in range(count)])
            groups = [[parts[i] for i in np.flatnonzero(owner == k)] for k in range(count)]
        else:
            groups = [parts]
        for group in groups:
            every = np.concatenate([p for p, *_ in group])
            base = every[every[:, 1] < every[:, 1].min() + 0.06 * np.ptp(every[:, 1])]
            root = np.array([base[:, 0].mean(), max(every[:, 1].min(), 0.0) if source not in SIDE_BY_SIDE else every[:, 1].min(), base[:, 2].mean()])
            out.append([(p - root, u, tri) for p, u, tri in group])
    return out, maps


class Mesh:
    def __init__(self):
        self.pos, self.uv, self.levels = [], [], [[], [], []]

    def add(self, pos, uv):
        first = len(self.pos)
        self.pos += list(pos)
        self.uv += list(uv)
        return first


def frame(uv, pos):
    """Unit axes along and across a leaf in its texture, root first."""
    middle = uv.mean(0)
    _, _, axes = np.linalg.svd(uv - middle, full_matrices=False)
    along, across = axes
    if np.corrcoef((uv - middle) @ along, np.linalg.norm(pos, axis=1))[0, 1] < 0:
        along = -along
    return middle, along, across


def fit(t, s, pos, at, width):
    """The leaf near `at`: position as a plane over the texture."""
    w = np.exp(-0.5 * ((t - at) / width) ** 2) + 1e-3
    a = np.column_stack((np.ones_like(t), t - at, s)) * w[:, None]
    return np.linalg.lstsq(a, pos * w[:, None], rcond=None)[0]


def leaf(mesh, pos, uv, segments, columns, small, grow):
    middle, along, across = frame(uv, pos)
    t, s = (uv - middle) @ along, (uv - middle) @ across
    t0, t1, s0, s1 = t.min(), t.max(), s.min(), s.max()

    def card(rows, cols, grow=1.0):
        p, u = [], []
        for at in np.linspace(t0, t1, rows + 1):
            near = fit(t, s, pos, at, (t1 - t0) / max(rows, 2))
            for c, side in enumerate(np.linspace(s0, s1, cols + 1)):
                if cols > 1:
                    # A bowl: each column follows the leaf there.
                    w = np.exp(-0.5 * (((t - at) / (0.3 * (t1 - t0))) ** 2 + ((s - side) / (0.3 * (s1 - s0))) ** 2)) + 1e-5
                    a = np.column_stack((np.ones_like(t), t - at, s - side)) * w[:, None]
                    p.append(np.linalg.lstsq(a, pos * w[:, None], rcond=None)[0][0])
                else:
                    p.append(near[0] + near[2] * side)
                u.append(middle + along * at + across * side)
        p = np.array(p)
        if grow != 1:
            p = p.mean(0) + (p - p.mean(0)) * grow
        return mesh.add(p, u)

    def grid(first, rows, cols, stride_r=1, stride_c=1):
        out, wide = [], cols + 1
        for r in range(0, rows, stride_r):
            for c in range(0, cols, stride_c):
                a, b = first + r * wide + c, first + r * wide + c + stride_c
                d, e = a + stride_r * wide, b + stride_r * wide
                out += [(a, b, e), (a, e, d)]
        return out

    first = card(segments, columns, 1.0 if grow is None else FULLER)
    mesh.levels[0] += grid(first, segments, columns)
    if grow is None:
        # A few long leaves: the same card in fewer steps.
        mesh.levels[1] += grid(first, segments, columns, max(1, segments // 2), columns)
        if small % 2 == 0:
            mesh.levels[2] += grid(first, segments, columns, segments, columns)
        return
    # Many small leaves: fewer and larger ones.
    for level, (every, size) in enumerate(grow, 1):
        if small % every == 0:
            mesh.levels[level] += grid(card(1, 1, size), 1, 1)


def stem(mesh, pos, uv, important):
    """A three-sided tube along the piece's long axis."""
    middle = pos.mean(0)
    _, _, axes = np.linalg.svd(pos - middle, full_matrices=False)
    axis = axes[0] if (axes[0] @ middle) >= 0 else -axes[0]
    t = (pos - middle) @ axis
    steps = 3 if important else 1
    rows = []
    muv, along, across = frame(uv, pos)
    ut, us = (uv - muv) @ along, (uv - muv) @ across
    if np.corrcoef(ut, t)[0, 1] < 0:
        ut, along = -ut, -along
    for i, at in enumerate(np.linspace(t.min(), t.max(), steps + 1)):
        w = np.exp(-0.5 * ((t - at) / (0.6 * np.ptp(t) / steps)) ** 2) + 1e-6
        center = (pos * w[:, None]).sum(0) / w.sum() + axis * (at - (t * w).sum() / w.sum())
        away = pos - middle - np.outer(t, axis)
        near = np.abs(t - at) < 0.7 * np.ptp(t) / steps
        ring = away[near] - away[near].mean(0) if near.any() else away
        rows.append((center, max(0.0025, 1.1 * np.sqrt((ring ** 2).sum(1).mean())), ut.min() + np.ptp(ut) * i / steps))
    side = axes[1]
    other = np.cross(axis, side)
    p, u = [], []
    for center, radius, v in rows:
        radius = min(radius, 0.03)
        for k in range(3):
            a = k * 2 * math.pi / 3
            p.append(center + radius * (math.cos(a) * side + math.sin(a) * other))
            u.append(muv + along * v + across * (us.min() + np.ptp(us) * (0.3 + 0.2 * k)))
    first = mesh.add(p, u)
    for i in range(steps):
        for k in range(3 if important else 1):
            a, b = first + 3 * i + k, first + 3 * i + (k + 1) % 3
            mesh.levels[0] += [(a, b, b + 3), (a, b + 3, a + 3)]
    if important:
        last = first + 3 * steps
        mesh.levels[1] += [(first, first + 1, last + 1), (first, last + 1, last), (first + 1, first + 2, last + 2), (first + 1, last + 2, last + 1)]
        mesh.levels[2] += [(first, first + 1, last + 1), (first, last + 1, last)]


def branches(mesh, pos, uv, tri):
    """A branched stem, cut down as `convert.py` cuts solid scans."""
    normals = pos - pos.mean(0)
    first = mesh.add(pos, uv)
    for level, target in enumerate((48, 18)):
        mesh.levels[level] += [tuple(row) for row in simplify(pos, normals, uv, tri, target) + first]


def build(folder, name):
    source, clump, segments, columns, gain = PLANTS[name]
    parts, maps = pieces(folder, source)
    mesh = Mesh()
    many = sum(len(parts[m]) for m, *_ in clump) > 60
    for index, x, z, turn, lean, scale in clump:
        c, s = math.cos(turn), math.sin(turn)
        cl, sl = math.cos(lean), math.sin(lean)
        # Lean along +Z, then turn that way round.
        move = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ np.array([[1, 0, 0], [0, cl, -sl], [0, sl, cl]])
        first = len(mesh.pos)
        spans = [np.ptp(p, axis=0).max() for p, *_ in parts[index]]
        leaves = 0
        for (pos, uv, tri), span in sorted(zip(parts[index], spans), key=lambda row: -row[1]):
            if span < 0.12 * max(spans) and many:
                continue
            if STEMS[source](*uv.mean(0)) and len(tri) > 400:
                branches(mesh, pos, uv, tri)
            elif STEMS[source](*uv.mean(0)):
                stem(mesh, pos, uv, span > 0.35 * max(spans) or not many)
            else:
                leaf(mesh, pos, uv, segments, columns, leaves, ((2, 1.7), (6, 2.5)) if many else None)
                leaves += 1
        for i in range(first, len(mesh.pos)):
            mesh.pos[i] = move @ mesh.pos[i] * scale + np.array([x, 0, z])
    pos, uv = np.array(mesh.pos, np.float32), np.array(mesh.uv, np.float32)
    # Drop what no level draws.
    used, order = np.unique(np.concatenate([np.ravel(rows) for rows in mesh.levels]), return_inverse=True)
    pos, uv, at = pos[used], uv[used], 0
    for level, rows in enumerate(mesh.levels):
        mesh.levels[level] = [tuple(row) for row in order[at:at + 3 * len(rows)].reshape(-1, 3)]
        at += 3 * len(rows)
    high = pos[:, 1].max()
    # Light from above and outside: soft foliage normals, and a darker heart.
    flat = np.zeros_like(pos)
    tri = np.array(mesh.levels[0] + mesh.levels[1] + mesh.levels[2])
    face = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    face[face[:, 1] < 0] *= -1
    for k in range(3):
        np.add.at(flat, tri[:, k], face)
    flat /= np.maximum(np.linalg.norm(flat, axis=1, keepdims=True), 1e-9)
    out = pos * (1, 0.6, 1) + (0, 0.25 * high, 0)
    out /= np.maximum(np.linalg.norm(out, axis=1, keepdims=True), 1e-9)
    normal = 0.6 * flat + 0.4 * out + (0, 0.25, 0)
    normal /= np.linalg.norm(normal, axis=1, keepdims=True)
    reach = np.hypot(pos[:, 0], pos[:, 2]) / np.hypot(pos[:, 0], pos[:, 2]).max()
    shade = 0.6 + 0.4 * np.clip(0.75 * pos[:, 1] / high + 0.5 * reach, 0, 1)
    color = np.column_stack((shade, shade, shade ** 0.9, np.ones_like(shade))).astype(np.float32)
    # Ambient light comes through the leaves, more of it open sky higher up, as in
    # the generated trees (tree_crown.gdshaderinc). Open sky alone turns them pale.
    light = np.column_stack((0.35 + 1.0 * (shade - 0.6), np.ones_like(shade))).astype(np.float32)
    # A card's front is the side its normal is on, counterclockwise as in glTF.
    levels = []
    for rows in mesh.levels:
        rows = np.array(rows)
        n = np.cross(pos[rows[:, 1]] - pos[rows[:, 0]], pos[rows[:, 2]] - pos[rows[:, 0]])
        flip = (n * normal[rows].sum(1)).sum(1) < 0
        rows[flip] = rows[flip][:, [0, 2, 1]]
        levels.append(rows.astype(np.uint32))
    texture(name, maps, os.path.join(folder, source, "Alpha.png"), gain)
    write(os.path.join(OUT, f"{name}.glb"), name, pos, normal.astype(np.float32), uv, light, color, levels)
    print(f"{name}: {len(pos)} vertices, {' / '.join(str(len(rows)) for rows in levels)} triangles, {np.ptp(pos[:, 0]):.2f} x {high:.2f} x {np.ptp(pos[:, 2]):.2f} m")


def texture(name, maps, alpha, gain, size=1024):
    color, _, arm = maps
    rgb = np.asarray(Image.open(color).convert("RGB").resize((size, size), Image.LANCZOS), np.float32)
    ao = np.asarray(Image.open(arm).convert("RGB").resize((size, size), Image.LANCZOS), np.float32)[..., 0] / 255
    mask = Image.open(alpha).convert("I") if Image.open(alpha).mode.startswith("I") else Image.open(alpha).convert("L")
    mask = np.asarray(mask, np.float32)
    mask = Image.fromarray(np.uint8(np.clip(mask / mask.max() * 255, 0, 255))).resize((size, size), Image.LANCZOS)
    gray = rgb @ np.array((0.3, 0.55, 0.15), np.float32)
    rgb = np.maximum(gray[..., None] + SATURATION * (rgb - gray[..., None]), 0)
    rgb = np.clip(rgb * np.array(gain, np.float32) * (1 - 0.5 * (1 - ao))[..., None], 0, 255)
    out = np.dstack((np.uint8(rgb), np.asarray(mask)))
    Image.fromarray(out, "RGBA").save(os.path.join(OUT, f"{name}.png"))


def write(path, name, pos, normal, uv, light, color, levels):
    blobs, views, accessors = [], [], []

    def add(array, target, kind, bounds=False):
        data = np.ascontiguousarray(array).tobytes()
        views.append({"buffer": 0, "byteOffset": sum(map(len, blobs)), "byteLength": len(data), "target": target})
        blobs.append(pad4(data))
        row = {"bufferView": len(views) - 1, "componentType": 5125 if array.dtype == np.uint32 else 5126,
               "count": array.size if kind == "SCALAR" else len(array), "type": kind}
        if bounds:
            row |= {"min": [float(v) for v in array.min(0)], "max": [float(v) for v in array.max(0)]}
        accessors.append(row)
        return len(accessors) - 1

    attributes = {"POSITION": add(pos, 34962, "VEC3", True), "NORMAL": add(normal, 34962, "VEC3"),
                  "TEXCOORD_0": add(uv, 34962, "VEC2"), "TEXCOORD_1": add(light, 34962, "VEC2"),
                  "COLOR_0": add(color, 34962, "VEC4")}
    lists = [add(rows.ravel(), 34963, "SCALAR") for rows in levels]
    gltf = {
        "asset": {"version": "2.0", "generator": "tools/polyhaven/plants.py"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0, "name": name}],
        # The lighter levels, and how far each may stand off the full plant.
        "meshes": [{"name": name, "extras": {"levels": lists[1:]},
                    "primitives": [{"attributes": attributes, "indices": lists[0], "material": 0}]}],
        "materials": [{"name": name, "doubleSided": True, "alphaMode": "MASK", "alphaCutoff": CUTOFF,
                       "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 0.85}}],
        "images": [{"uri": f"{name}.png"}], "textures": [{"sampler": 0, "source": 0}],
        "samplers": [{"wrapS": 33071, "wrapT": 33071}],
        "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": sum(map(len, blobs))}],
    }
    js = pad4(json.dumps(gltf, separators=(",", ":")).encode(), b" ")
    body = b"".join(blobs)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, 28 + len(js) + len(body)))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(body), 0x004E4942) + body)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("sources")
    parser.add_argument("names", nargs="*", default=[])
    options = parser.parse_args()
    for plant in options.names or PLANTS:
        build(options.sources, plant)
