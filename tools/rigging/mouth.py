"""Give a bound dinosaur a jaw that opens: a rigid skull, a rigid lower jaw,
skin that stretches only at the corner of the mouth, and a mouth inside.

rig.py's binding spreads the weight of the head and jaw bones over the whole
head by distance, so opening the jaw used to bend the snout and the throat
like rubber (Matt, 2026-12-21: "some carnivores jaws get very distorted when
they roar"). rig.py runs this step last. To run it on installed models alone:

    python tools/rigging/mouth.py assets/models [names...]

The mesh is cut once. The GLB's `mouth` extra records where the added
geometry starts, so rig.py --rerig can bind it afresh.
"""

import argparse
import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image

# Side view, (z, y) in meters on the installed model, hips at z = 0.
#   hinge   where the jaw turns
#   line    the mouth from its corner to past the snout. Skin above it is
#           skull, below it is jaw. Past a beak that overhangs the jaw it drops.
#   tip     where that drop starts: the lining ends there
#   throat  how far under the hinge an upright neck starts and stops to follow
#   closed  the lips are one surface: cut along the line and line the mouth
#   teeth   spacing, length and half width of added teeth (closed mouths of
#           animals whose teeth would show), and how far inside the lip
MOUTHS = {
    "tyrannosaur": dict(
        hinge=(3.389, 3.327),
        line=[(3.696, 3.367), (3.981, 3.286), (4.322, 3.122), (4.549, 3.122), (5.118, 3.143)],
    ),
    "spinosaur": dict(
        hinge=(4.307, 4.729),
        line=[(4.651, 4.729), (4.885, 4.698), (5.298, 4.541), (5.710, 4.384), (6.536, 4.384)],
    ),
    "sauropod": dict(
        hinge=(8.488, 10.693),
        line=[(8.664, 10.728), (8.805, 10.705), (8.981, 10.682), (9.069, 10.630), (9.157, 10.583), (9.333, 10.514), (9.509, 10.474), (9.633, 10.479), (10.038, 10.462)],
        throat=(0.45, 1.0),
        closed=True,
    ),
    "raptor": dict(
        hinge=(2.05, 3.09),
        line=[(2.21, 3.06), (2.37, 3.03), (2.55, 2.98), (2.72, 2.94), (3.08, 2.94)],
        throat=(0.28, 0.75),
    ),
    "theropod": dict(
        hinge=(3.00, 3.39),
        line=[(3.28, 3.35), (3.49, 3.31), (3.64, 3.23), (3.85, 3.13), (4.26, 3.09)],
        throat=(0.40, 0.95),
    ),
    "crocodilian": dict(
        hinge=(3.50, 1.78),
        line=[
            (3.85, 1.690), (3.90, 1.665), (4.00, 1.640), (4.20, 1.645), (4.40, 1.645), (4.47, 1.605), (4.60, 1.592),
            (4.75, 1.605), (4.84, 1.640), (4.92, 1.575), (5.00, 1.550), (5.2, 1.555),
        ],
        closed=True,
        teeth=dict(every=0.105, length=0.10, width=0.022, inset=0.06),
    ),
    "pterosaur": dict(
        hinge=(3.60, 4.20),
        line=[
            (3.74, 4.19), (3.85, 4.16), (4.00, 4.11), (4.20, 4.02), (4.50, 3.86), (4.80, 3.69), (5.00, 3.575),
            (5.40, 3.355), (5.80, 3.12), (6.10, 2.945), (6.22, 2.885), (6.4, 2.80),
        ],
        closed=True,
    ),
    "hadrosaur": dict(
        hinge=(3.942, 3.310),
        line=[(4.435, 3.396), (4.599, 3.349), (4.709, 3.302), (4.796, 3.231), (4.873, 3.184), (4.960, 3.152), (5.015, 3.140), (5.059, 2.995), (5.475, 2.364)],
        tip=4.982,
        closed=True,
    ),
    "ceratopsian": dict(
        hinge=(3.594, 1.808),
        line=[(3.903, 1.750), (4.097, 1.719), (4.185, 1.654), (4.273, 1.616), (4.361, 1.577), (4.449, 1.519), (4.493, 1.496), (4.520, 1.346), (4.934, 0.769)],
        tip=4.475,
        closed=True,
    ),
    "stegosaur": dict(
        hinge=(3.366, 1.760),
        line=[(3.581, 1.693), (3.694, 1.697), (3.780, 1.709), (3.840, 1.723), (3.884, 1.717), (3.914, 1.709), (3.935, 1.564), (4.229, 1.173)],
        tip=3.909,
        closed=True,
    ),
    "ankylosaur": dict(
        hinge=(2.95, 1.40),
        line=[
            (3.08, 1.415), (3.20, 1.45), (3.30, 1.435), (3.40, 1.385), (3.46, 1.345), (3.50, 1.335), (3.605, 1.283),
            (3.62, 1.15), (3.8, 1.0),
        ],
        tip=3.60,
        closed=True,
    ),
    "thescelosaur": dict(
        hinge=(1.44, 1.81),
        line=[(1.57, 1.817), (1.60, 1.818), (1.65, 1.80), (1.692, 1.787), (1.70, 1.70), (1.8, 1.5)],
        tip=1.69,
        closed=True,
    ),
}
THROAT, GUM, TOOTH = (46, 17, 18), (104, 50, 47), (214, 202, 172)
PATCH = 32  # texels a side at most (tight layouts leave less) for each paint, in a part of the texture nothing uses
RINGS = [0.0, 0.15, 0.5, 1.0]  # from the lip to the middle of the mouth


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def below(spec, v):
    """Meters under the mouth's line, positive on the jaw's side."""
    z, y = np.array(spec["line"]).T
    return np.interp(v[:, 2], z, y) - v[:, 1]


def frame(spec):
    hinge, corner = np.array(spec["hinge"]), np.array(spec["line"][0])
    reach = np.linalg.norm(corner - hinge)
    tip = np.array(spec["line"][-1])
    return hinge, corner, (corner - hinge) / reach, reach, np.linalg.norm(tip - corner)


def neck_below(spec, v):
    """1 on the head, fading to 0 down the throat of an upright neck."""
    if "throat" not in spec:
        return np.ones(len(v))
    near, far = spec["throat"]
    return 1 - smooth(near, far, spec["hinge"][1] - v[:, 1])


def share(spec, v, side=None):
    """How much of a head vertex the jaw carries. `side` (+1 jaw, -1 skull)
    settles the vertices of the cut itself, which lie on the line."""
    hinge, corner, axis, reach, length = frame(spec)
    q = v[:, [2, 1]]
    u = (q - hinge) @ axis  # ahead of the hinge
    h = below(spec, v)
    # Behind the corner continue the line straight back through the hinge.
    back = (q - hinge) @ np.array([axis[1], -axis[0]])
    behind = q[:, 0] < corner[0]
    h = np.where(behind, back, h)
    if side is not None:
        h = np.where(side == 0, h, side * 1e-6)
    # The skin at the corner folds. Ahead of it the lips part cleanly.
    band = 0.10 * reach + 0.55 * np.clip(reach - u, 0, None)
    part = np.maximum(smooth(0, 1, np.abs(h) / band), np.where(behind, 0, smooth(0, 0.14 * length, q[:, 0] - corner[0])))
    f = 0.5 + 0.5 * np.sign(h) * part
    # The throat follows the jaw less and less behind the hinge.
    return f * smooth(-0.7 * reach, 0.6 * reach, u) * neck_below(spec, v)


def rebind(spec, names, v, ids, weights, side=None):
    """Skull and jaw rigid ahead of the hinge, the neck's hold on them gone."""
    k = {n: i for i, n in enumerate(names)}
    full = np.zeros((len(v), len(names)))
    np.put_along_axis(full, ids.astype(int), weights, axis=1)
    head, jaw, neck = k["head"], k["jaw"], k["neck2"]
    _, _, axis, reach, _ = frame(spec)
    u = (v[:, [2, 1]] - np.array(spec["hinge"])) @ axis
    held = full[:, head] + full[:, jaw]
    skull = held + full[:, neck] > 0.5
    firm = np.where(skull, smooth(-0.6 * reach, 0.8 * reach, u), 0) * neck_below(spec, v)
    total = held + (1 - held) * firm
    others = full.copy()
    others[:, [head, jaw]] = 0
    others *= ((1 - total) / np.maximum(others.sum(1), 1e-9))[:, None]
    f = share(spec, v, side)
    others[:, head] = total * (1 - f)
    others[:, jaw] = total * f
    top = np.argsort(-others, axis=1)[:, :4]
    w = np.take_along_axis(others, top, axis=1)
    return top.astype(np.uint8), (w / w.sum(1, keepdims=True)).astype(np.float32)


def cut(spec, v, attrs, faces, head):
    """Split the triangles the mouth's line crosses and part the lips.
    Returns vertices, attributes, faces, the side of each vertex and the
    lip edges as (jaw?, a, b)."""
    h = below(spec, v)
    h = np.where(np.abs(h) < 1e-5, 1e-5, h)
    corner = spec["line"][0][0]
    new_v, new_a, side = [], [], []
    made = {}

    def crossing(a, b):
        key = (min(a, b), max(a, b))
        if key not in made:
            a, b = key
            t = h[a] / (h[a] - h[b])
            i = len(v) + len(new_v)
            for s in (-1, 1):  # skull, jaw
                new_v.append(v[a] + (v[b] - v[a]) * t)
                new_a.append(attrs[a] + (attrs[b] - attrs[a]) * t)
                side.append(s)
            made[key] = i
        return made[key]

    out, lips = [], []
    f = h[faces]
    crossed = (f.min(1) < 0) & (f.max(1) > 0) & head[faces].all(1)
    for tri, split in zip(faces.tolist(), crossed):
        if not split:
            out.append(tri)
            continue
        # Turn the lone vertex to the front.
        up = [h[i] < 0 for i in tri]
        lone = up.index(sum(up) == 1)
        a, b, c = tri[lone:] + tri[:lone]
        zs = [v[a][2] + (v[x][2] - v[a][2]) * h[a] / (h[a] - h[x]) for x in (b, c)]
        if min(zs) < corner:
            out.append(tri)
            continue
        ab, ac = crossing(a, b), crossing(a, c)
        s = int(h[a] > 0)  # index 0 is the skull's copy, 1 the jaw's
        out += [[a, ab + s, ac + s], [ab + 1 - s, b, c], [ab + 1 - s, c, ac + 1 - s]]
        # In the order that faces into the mouth once a ring is added.
        lips.append((s, ab + s, ac + s))
        lips.append((1 - s, ac + 1 - s, ab + 1 - s))
    attrs = np.concatenate([attrs, new_a]).astype(np.float32)
    v = np.concatenate([v, new_v]).astype(np.float32)
    side = np.concatenate([np.zeros(len(h)), side])
    out, lips = drop_crumbs(v, np.array(out), side, len(h), lips)
    return v, attrs, out, side, lips


def drop_crumbs(v, faces, side, first, lips, most=60):
    """Slivers the cut leaves hanging free, where the line grazes a beak."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components

    _, weld = np.unique(np.c_[v.round(5), side], axis=0, return_inverse=True)
    f = weld.ravel()[faces]
    n = f.max() + 1
    links = coo_matrix((np.ones(2 * len(f)), (f[:, [0, 1]].ravel(), f[:, [1, 2]].ravel())), (n, n))
    group = connected_components(links, directed=False)[1][f[:, 0]]
    touched = np.isin(group, group[(faces >= first).any(1)])
    crumb = touched & (np.bincount(group)[group] < most)
    if crumb.any():
        gone = {tuple(sorted(e)) for t in faces[crumb].tolist() for e in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0]))}
        lips = [e for e in lips if tuple(sorted(e[1:])) not in gone]
    return faces[~crumb], lips


def lining(spec, v, normals, lips, paints):
    """Palate and floor: rings from each lip edge to the middle of the mouth."""
    throat, gum, tooth = paints
    corner = spec["line"][0][0]
    lip = np.array(sorted({i for _, a, b in lips for i in (a, b)}))
    tip = v[lip, 2].max()
    middle = (v[lip, 0].min() + v[lip, 0].max()) / 2
    # Generated meshes hold folds inside the lips. Line the mouth from the skin.
    wide = np.abs(v[lip, 0] - middle)
    outer = np.array([wide[np.abs(v[lip, 2] - z) < 0.02 * (tip - corner)].max() for z in v[lip, 2]])
    skin = set(lip[(wide > 0.75 * outer) | (v[lip, 2] > tip - 0.04 * (tip - corner))].tolist())
    end = spec.get("tip", np.inf)
    lips = [e for e in lips if e[1] in skin and e[2] in skin and max(v[e[1], 2], v[e[2], 2]) < end]
    lip = sorted({i for _, a, b in lips for i in (a, b)})
    out_v, out_n, out_uv, out_f, out_side = [], [], [], [], []
    base = len(v)
    ring = {}
    for jaw in (0, 1):
        for i in sorted({i for s, a, b in lips if s == jaw for i in (a, b)}):
            p = v[i]
            deep = np.clip((p[2] - corner) / (tip - corner), 0, 1)
            half = abs(p[0] - middle)
            room = spec.get("arch", 0.35) * half * np.sqrt(np.clip(deep / 0.2, 0, 1)) * (-1 if jaw else 1)
            ring[i] = base + len(out_v)
            for r in RINGS:
                out_v.append((p[0] + (middle - p[0]) * r, p[1] + room * smooth(0.05, 0.9, r), p[2]))
                tilt = np.array((np.sign(middle - p[0]) * (1 - r) * 0.5, 1.0 if jaw else -1.0, 0))
                out_n.append(tilt / np.linalg.norm(tilt))
                out_uv.append(throat + (gum - throat) * smooth(0.05, 0.6, deep))
                out_side.append(1 if jaw else -1)
    for _, a, b in lips:
        a, b = ring[a], ring[b]
        for k in range(len(RINGS) - 1):
            out_f += [[b + k, a + k, a + k + 1], [b + k, a + k + 1, b + k + 1]]
    teeth = spec.get("teeth")
    if teeth:
        for jaw in (0, 1):
            row = v[sorted({i for s, a, b in lips if s == jaw for i in (a, b)})]
            for sign in (-1, 1):
                one = row[(row[:, 0] - middle) * sign > 0]
                one = one[np.argsort(one[:, 2])]
                stops = np.arange(corner + 0.2 * (tip - corner) + jaw * teeth["every"] / 2, tip - 0.02, teeth["every"])
                for n, z in enumerate(stops):
                    x = np.interp(z, one[:, 2], one[:, 0])
                    x += np.sign(middle - x) * teeth["inset"]
                    size = 0.75 + 0.35 * np.sin(n * 2.4)  # crocodile teeth are uneven
                    long, w = teeth["length"] * size * (1 if jaw else -1), teeth["width"] * (0.6 + 0.4 * size)
                    root = np.interp(z, one[:, 2], one[:, 1]) - 0.25 * long
                    first = base + len(out_v)
                    sides = 6
                    for c in range(sides):
                        t = 2 * np.pi * c / sides
                        out_v.append((x + w * np.cos(t), root, z + w * np.sin(t)))
                        out_n.append((np.cos(t), 0, np.sin(t)))
                        out_uv.append(tooth)
                        out_side.append(1 if jaw else -1)
                    out_v.append((x, root + 1.25 * long, z))
                    out_n.append((0, np.sign(long), 0))
                    out_uv.append(tooth)
                    out_side.append(1 if jaw else -1)
                    for c in range(sides):
                        tri = [first + c, first + (c + 1) % sides, first + sides]
                        out_f.append(tri if jaw == 0 else tri[::-1])
    return tuple(np.array(a, np.float32) for a in (out_v, out_n, out_uv)) + (np.array(out_f), np.array(out_side))


def paint(uv, faces, textures):
    """Color the mouth in a corner of the texture no triangle uses. Returns
    the texture coordinates of the throat, the gums and the teeth."""
    import rig
    from scipy.ndimage import distance_transform_cdt

    size = textures["albedo"].size[0]
    owner, _ = rig.raster(uv, faces.ravel(), size)
    free = np.pad(owner < 0, 1)[1:-1, 1:-1]
    free[[0, -1]] = free[:, [0, -1]] = False
    room = distance_transform_cdt(free, "chessboard")
    spots = []
    # One patch fades from the throat to the gums, one is ivory.
    for ends in ((THROAT, GUM), (TOOTH, TOOTH)):
        y, x = np.unravel_index(room.argmax(), room.shape)
        half = min(PATCH // 2, int(room[y, x]) - 2)
        if half < 8:
            raise SystemExit(f"no room in the texture for the mouth ({room[y, x]} texels)")
        inside = np.clip((np.arange(2 * half) - 4) / (2 * half - 9), 0, 1)[None, :, None]
        fade = np.array(ends[0]) + (np.array(ends[1]) - ends[0]) * inside
        for name, rgb in (("albedo", fade), ("normal", (128, 128, 255)), ("orm", (255, 120, 0))):
            block = np.broadcast_to(np.round(rgb), (2 * half, 2 * half, 3)).astype(np.uint8)
            textures[name].paste(Image.fromarray(block), (x - half, y - half))
        free[y - half : y + half, x - half : x + half] = False
        room = distance_transform_cdt(free, "chessboard")
        spots += [np.array((x - half + at + 0.5, y + 0.5)) / size for at in (4, 2 * half - 5)]
    return spots[0], spots[1], spots[2]


def open_mouth(model, names, joints, v, normals, uv, faces, ids, weights, textures, marks):
    """The whole step on a bound mesh centered at the hips. `joints` maps a
    name to its position and is updated in place. Returns the new mesh."""
    spec = MOUTHS.get(model)
    if spec is None:
        return v, normals, uv, faces, ids, weights
    names = list(names)
    old = marks.get("mouth")
    if old:
        side = np.zeros(len(v))
        side[old["cut"] :] = np.tile((-1, 1), (old["lining"] - old["cut"]) // 2).tolist() + old["sides"]
    elif spec.get("closed"):
        held = np.where(np.isin(ids, [names.index(n) for n in ("head", "jaw", "neck2")]), weights, 0).sum(1)
        first = len(v)
        paints = paint(uv, faces, textures)
        attrs = np.concatenate([normals, uv, weights], 1)
        v, attrs, faces, side, lips = cut(spec, v, attrs, faces, held > 0.5)
        lined = len(v)
        normals, uv, weights = attrs[:, :3], attrs[:, 3:5], attrs[:, 5:]
        normals = normals / np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
        ids = np.concatenate([ids, np.tile([names.index(n) for n in ("head", "jaw", "neck2", "neck1")], (lined - first, 1))])
        weights[first:] = (1, 0, 0, 0)
        a, b, c, d, e = lining(spec, v, normals, lips, paints)
        v, normals, uv = np.concatenate([v, a]), np.concatenate([normals, b]), np.concatenate([uv, c])
        faces, side = np.concatenate([faces, d]), np.concatenate([side, e])
        ids = np.concatenate([ids, np.tile(ids[-1:], (len(a), 1))])
        weights = np.concatenate([weights, np.tile(weights[-1:], (len(a), 1))])
        marks["mouth"] = dict(cut=first, lining=lined, sides=[int(s) for s in e])
        print(f"{model}: mouth cut with {len(lips)} lip edges, {len(v) - first} vertices added")
    else:
        side = np.zeros(len(v))
        marks["mouth"] = dict(cut=len(v), lining=len(v), sides=[])
    ids, weights = rebind(spec, names, v, ids, weights, side)
    x = joints["head"][0]
    joints["jaw"] = np.array([x, spec["hinge"][1], spec["hinge"][0]])
    return v, normals.astype(np.float32), uv.astype(np.float32), faces, ids, weights


def install(folder, model):
    """Rewrite one installed GLB: mesh, weights and jaw joint. Everything
    else (skeleton, clips) is copied."""
    path = folder / f"{model}.glb"
    raw = path.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + size])
    data = raw[28 + size :]
    kinds = {5126: "<f4", 5123: "<u2", 5121: "u1"}
    widths = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}

    def read(i):
        a = doc["accessors"][i]
        start = doc["bufferViews"][a["bufferView"]]["byteOffset"]
        return np.frombuffer(data, kinds[a["componentType"]], a["count"] * widths[a["type"]], start).reshape(-1, widths[a["type"]]).copy()

    arrays = {i: read(i) for i in range(len(doc["accessors"]))}
    prim = doc["meshes"][0]["primitives"][0]
    at = {k: prim["attributes"][k] for k in ("POSITION", "NORMAL", "TEXCOORD_0", "JOINTS_0", "WEIGHTS_0")}
    nodes = doc["nodes"]
    skin = doc["skins"][0]
    names = [nodes[i]["name"] for i in skin["joints"]]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    joints = {}
    for i in skin["joints"]:
        joints[nodes[i]["name"]] = np.array(nodes[i]["translation"]) + (joints[nodes[parent[i]]["name"]] if i in parent else 0)
    textures = {s: Image.open(folder / f"{model}_{s}.png").convert("RGB") for s in ("albedo", "normal", "orm")}
    marks = doc["asset"].setdefault("extras", {})
    if "mouth" in marks:
        # Binding its own result again would move ever more neck to the skull.
        print(f"{model}: has its mouth already. Restore the earlier GLB and maps to change it, or use rig.py --rerig")
        return
    fresh = MOUTHS[model].get("closed")
    result = open_mouth(
        model, names, joints, *(arrays[at[k]] for k in ("POSITION", "NORMAL", "TEXCOORD_0")),
        arrays[prim["indices"]].reshape(-1, 3), arrays[at["JOINTS_0"]], arrays[at["WEIGHTS_0"]], textures, marks,
    )
    for key, value in zip(("POSITION", "NORMAL", "TEXCOORD_0", None, "JOINTS_0", "WEIGHTS_0"), result):
        arrays[at[key] if key else prim["indices"]] = value if key else value.reshape(-1, 1)
    assert len(result[0]) < 65536
    jaw = names.index("jaw")
    nodes[skin["joints"][jaw]]["translation"] = (joints["jaw"] - joints["head"]).tolist()
    arrays[skin["inverseBindMatrices"]][jaw, 12:15] = -joints["jaw"]
    binary = bytearray()
    for i, a in enumerate(doc["accessors"]):
        block = np.ascontiguousarray(arrays[i], kinds[a["componentType"]])
        binary.extend(bytes(-len(binary) % 4))
        doc["bufferViews"][a["bufferView"]].update(byteOffset=len(binary), byteLength=block.nbytes)
        binary.extend(block.tobytes())
        a["count"] = len(block)
        if "min" in a and i == at["POSITION"]:
            a.update(min=block.min(0).tolist(), max=block.max(0).tolist())
    binary.extend(bytes(-len(binary) % 4))
    doc["buffers"][0]["byteLength"] = len(binary)
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path.write_bytes(
        struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(binary))
        + struct.pack("<I4s", len(text), b"JSON") + text
        + struct.pack("<I4s", len(binary), b"BIN\0") + binary
    )
    if fresh:
        for suffix, image in textures.items():
            image.save(folder / f"{model}_{suffix}.png")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", type=Path)
    parser.add_argument("names", nargs="*", metavar="name")
    args = parser.parse_args()
    unknown = sorted(set(args.names) - MOUTHS.keys())
    if unknown:
        parser.error(f"no mouth recorded for {', '.join(unknown)} (choose from {', '.join(MOUTHS)})")
    for key in args.names or MOUTHS:
        install(args.folder, key)
