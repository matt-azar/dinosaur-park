"""Bake the far trees' octahedral impostor atlas from the installed tree models.

    uv run --with numpy --with pillow --with scipy python tools/landscape/forest.py

Reads every tree in `KEYS` from `assets/standalone/environment/<key>.glb` (and its
atlas PNG) and writes `assets/environment/forest_views.png` (albedo, alpha = cover)
and `forest_normals.jpg` (object-space normals). Each tree gets a GRID x GRID block
of TILE-pixel views taken from directions on the upper hemisphere, laid out by the
hemi-octahedral map, and the blocks sit COLS to a row in `KEYS` order (the order of
`policy.tree_keys`). `godot/shaders/zig_tree_impostor.gdshader` uses the same map,
frame basis and span (`basis`, `SPAN`); keep the three in step.

Generated trees (TEXCOORD_1.y = 1, see tools/trees/glb.py) darken their leaves by
the baked crown light (TEXCOORD_1.x) here, as the model shader does near.
"""

import json
import struct
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

KEYS = ("conifer_a", "conifer_c", "conifer_b", "cycad_a", "cycad_b", "broadleaf_a", "broadleaf_c", "broadleaf_b", "giant_a", "giant_c", "giant_b")
TILE, GRID, COLS = 96, 6, 4
SPAN = 1.035  # the far quad is the bounds' diagonal x SPAN wide (src/godot/gpu.zig)
MODELS = Path("assets/standalone/environment")
ART = Path("assets/environment")


def read_glb(path):
    """Positions, normals, uvs, uv2s (or None) and triangle indices of a one-primitive GLB."""
    data = path.read_bytes()
    jlen = struct.unpack_from("<I", data, 12)[0]
    j = json.loads(data[20 : 20 + jlen])
    blob = data[20 + jlen + 8 :]
    prim = j["meshes"][0]["primitives"][0]

    def acc(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        dt = {5126: "<f4", 5125: "<u4", 5123: "<u2"}[a["componentType"]]
        off = v.get("byteOffset", 0) + a.get("byteOffset", 0)
        out = np.frombuffer(blob, dt, a["count"] * n, off)
        return out.reshape(-1, n) if n > 1 else out

    at = prim["attributes"]
    uv2 = acc(at["TEXCOORD_1"]) if "TEXCOORD_1" in at else None
    return acc(at["POSITION"]), acc(at["NORMAL"]), acc(at["TEXCOORD_0"]), uv2, acc(prim["indices"]).reshape(-1, 3)


def frame_dir(fx, fy):
    """Direction toward the viewer of frame (fx, fy): the hemi-octahedral map at grid points."""
    g = np.array([fx, fy], float) / (GRID - 1) * 2 - 1
    ox, oz = (g[0] + g[1]) * 0.5, (g[0] - g[1]) * 0.5
    d = np.array([ox, 1 - abs(ox) - abs(oz), oz])
    return d / np.linalg.norm(d)


def basis(d):
    """Right and up of the view along d. The shader builds the same pair."""
    r = np.cross([0.0, 1.0, 0.0], d)
    if np.linalg.norm(r) < 1e-4:
        r = np.array([1.0, 0.0, 0.0])
    r /= np.linalg.norm(r)
    return r, np.cross(d, r)


def render(size, pos, nrm, uv, faces, texture, shade, d):
    """Orthographic albedo and normal view of the tree from direction d."""
    center = (pos.min(0) + pos.max(0)) / 2
    span = np.linalg.norm(np.ptp(pos, axis=0)) * SPAN
    r, u = basis(d)
    proj = np.stack([(pos - center) @ r, (pos - center) @ u, (pos - center) @ d], 1)
    proj[:, :2] = size * (0.5 + proj[:, :2] * [1, -1] / span) - 0.5
    color = np.zeros((size, size, 4), np.float32)
    normal = np.zeros((size, size, 3), np.float32)
    depth = np.full((size, size), -np.inf)
    th, tw = texture.shape[:2]
    for idx in faces:
        tri = proj[idx]
        x0, y0 = np.maximum(0, np.ceil(tri[:, :2].min(0)).astype(int))
        x1, y1 = np.minimum(size - 1, np.floor(tri[:, :2].max(0)).astype(int))
        if x1 < x0 or y1 < y0:
            continue
        a, b, c = tri
        ab, ac = b - a, c - a
        det = ab[0] * ac[1] - ab[1] * ac[0]
        if abs(det) < 1e-9:
            continue
        y, x = np.mgrid[y0 : y1 + 1, x0 : x1 + 1]
        s = ((x - a[0]) * ac[1] - (y - a[1]) * ac[0]) / det
        t = (ab[0] * (y - a[1]) - ab[1] * (x - a[0])) / det
        z = a[2] + s * ab[2] + t * ac[2]
        mask = (s >= 0) & (t >= 0) & (s + t <= 1) & (z > depth[y, x])
        if not mask.any():
            continue
        w = np.stack((1 - s[mask] - t[mask], s[mask], t[mask]), axis=-1)
        coords = np.clip(w @ uv[idx], 0, 0.999999) * [tw, th]
        samples = texture[coords[:, 1].astype(int), coords[:, 0].astype(int)]
        solid = samples[:, 3] >= 107
        yy, xx = y[mask][solid], x[mask][solid]
        depth[yy, xx] = z[mask][solid]
        color[yy, xx, :3] = samples[solid, :3] * (w[solid] @ shade[idx])[:, None]
        color[yy, xx, 3] = 1
        n = w[solid] @ nrm[idx]
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
        # Face the viewer: the near shaders flip back faces the same way.
        n *= np.where(n @ d < 0, -1.0, 1.0)[:, None]
        normal[yy, xx] = n * 0.5 + 0.5
    return color, normal


def tile(pos, nrm, uv, faces, texture, shade, d):
    """A TILE view, supersampled 2x, edge-padded so mipmaps keep the leaf color."""
    color, normal = render(TILE * 2, pos, nrm, uv, faces, texture, shade, d)

    def down(v):
        return v.reshape(TILE, 2, TILE, 2, -1).sum(axis=(1, 3))

    cover = down(color[:, :, 3:])[:, :, 0]
    keep = np.maximum(cover, 1)[:, :, None]
    rgb = down(color[:, :, :3]) / keep
    nrm_out = down(normal * color[:, :, 3:]) / keep
    empty = cover == 0
    near = distance_transform_edt(empty, return_distances=False, return_indices=True)
    rgb = rgb[near[0], near[1]]
    nrm_out = nrm_out[near[0], near[1]]
    # A one-pixel clear border so neighbors never bleed in at the first mips.
    alpha = cover / 4
    alpha[[0, -1], :] = 0
    alpha[:, [0, -1]] = 0
    rgba = np.dstack([rgb, alpha * 255])
    return np.rint(rgba).clip(0, 255).astype(np.uint8), np.rint(nrm_out * 255).clip(0, 255).astype(np.uint8)


def bake():
    rows = -(-len(KEYS) // COLS)
    block = TILE * GRID
    rgba = np.zeros((rows * block, COLS * block, 4), np.uint8)
    normals = np.full((rows * block, COLS * block, 3), 128, np.uint8)
    for i, key in enumerate(KEYS):
        pos, nrm, uv, uv2, faces = read_glb(MODELS / f"{key}.glb")
        texture = np.asarray(Image.open(MODELS / f"{key}.png").convert("RGBA")).astype(np.float32)
        shade = np.ones(len(pos), np.float32) if uv2 is None or uv2[:, 1].max() < 0.5 else 0.55 + 0.45 * uv2[:, 0]
        by, bx = (i // COLS) * block, (i % COLS) * block
        for fy in range(GRID):
            for fx in range(GRID):
                y, x = by + fy * TILE, bx + fx * TILE
                rgba[y : y + TILE, x : x + TILE], normals[y : y + TILE, x : x + TILE] = tile(pos, nrm, uv, faces, texture, shade, frame_dir(fx, fy))
        print(key, "baked", flush=True)
    Image.fromarray(rgba).save(ART / "forest_views.png", optimize=True)
    Image.fromarray(normals).save(ART / "forest_normals.jpg", quality=92, subsampling=0)


if __name__ == "__main__":
    bake()
