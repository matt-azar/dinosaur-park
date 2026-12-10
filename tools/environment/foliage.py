"""Bake the dense tree surface into intersecting cutout layers for instancing."""

import io
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh


LEAF_LIFT = {'giant_a': 1.42, 'giant_b': 1.32}


def add_cycad_fronds(source, atlas, rows, indices, distant, size):
    # Image-to-3D retains the stout trunk but loses the thin leaflet tips.
    # Sample the reference's upper left frond onto curved, two-sided strips.
    old_height, width = atlas.shape[:2]
    tile = width // 4
    for row in rows:
        row[-1] *= old_height / (old_height + tile)
    atlas = np.pad(atlas, ((0, tile), (0, 0), (0, 0)))
    ref = np.asarray(Image.open(source.parent / "refs" / (source.stem + ".jpg")).convert("RGB"))
    yy, xx = np.mgrid[0:tile, 0:tile] / (tile - 1)
    across, t = xx * 2 - 1, 1 - yy
    u = 0.48 - 0.398 * t + 0.035 * across
    v = 0.49 - 0.23 * t - 0.075 * np.sin(t * np.pi) + 0.056 * across
    green = (ref[:, :, 1].astype(float) > ref[:, :, 0] * 0.96) & (ref.min(2) < 120)
    near = distance_transform_edt(~green, return_distances=False, return_indices=True)
    y = (v * (ref.shape[0] - 1)).astype(int)
    x = (u * (ref.shape[1] - 1)).astype(int)
    patch = atlas[old_height:, :tile]
    patch[:, :, :3] = ref[near[0, y, x], near[1, y, x]]
    mask = Image.new("L", (tile, tile))
    pen = ImageDraw.Draw(mask)
    spine = tile // 2
    pen.line([(spine, tile - 2), (spine, 2)], fill=255, width=3)
    for t0 in np.linspace(0.03, 0.89, 30):
        length = (0.04 + 0.40 * np.sin(np.pi * t0) ** 0.68) * (1 - 0.25 * t0)
        for side in [-1, 1]:
            root = (1 - t0) * (tile - 5) + 2
            tip = (spine + side * length * tile, root - (0.035 + 0.10 * length) * tile)
            pen.polygon(
                [
                    (spine, root + 1),
                    (spine + side * 0.48 * length * tile, root - 2),
                    tip,
                    (spine + side * 0.43 * length * tile, root - 5),
                    (spine, root - 3),
                ],
                fill=255,
            )
    patch[:, :, 3] = np.asarray(mask)
    crowns = [(-0.04, 0.0)] if source.stem == "cycad_a" else [(-0.20, 0.07), (0.22, 0.06)]
    for ci, (cx, cz) in enumerate(crowns):
        centre = np.array([cx * size[0], 0.64 * size[1], cz * size[2]])
        for ring, count in enumerate((12, 8)):
            for k in range(count):
                angle = 2 * np.pi * (k + 0.32 * ring + 0.19 * ci) / count
                axis = np.array([np.cos(angle), 0, np.sin(angle)])
                side = np.array([-axis[2], 0, axis[0]])
                first = len(rows)
                reach = (1.70 if len(crowns) == 1 else 1.30) * (1 - 0.24 * ring)
                for j in range(7):
                    t = j / 6
                    height = (0.73 + 0.16 * ring) * np.sin(np.pi * t * 0.82) + (0.49 * ring - 0.23) * t
                    mid = centre + axis * reach * t + [0, height, 0]
                    n = np.array([0.40 * axis[0], 1.0, 0.40 * axis[2]])
                    n /= np.linalg.norm(n)
                    for sign in [-1, 1]:
                        pos = mid + sign * side * (0.22 + 0.05 * ring)
                        uv = [
                            (0.5 + (tile - 1) * (sign + 1) * 0.5) / width,
                            (old_height + 0.5 + (tile - 1) * (1 - t)) / (tile + old_height),
                        ]
                        rows.append([*pos, *n, *uv])
                    if j:
                        a = first + (j - 1) * 2
                        indices.extend([a, a + 1, a + 3, a, a + 3, a + 2])
                    if j in (2, 4, 6) and k % 2 == 0:
                        a = first + (j - 2) * 2
                        distant.extend([a, a + 1, a + 5, a, a + 5, a + 4])
    return atlas


def build_tree(source, output, size):
    doc, verts, normals, uv, index, images = read_mesh(source)
    material = doc["materials"][doc["meshes"][0]["primitives"][0].get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = np.asarray(Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB"))
    faces = index.reshape(-1, 3)
    tri = verts[faces]
    area = np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1)
    rng = np.random.default_rng(427)
    # Uniform area sampling preserves the holes between fronds and branches.
    points, colors = [], []
    for _ in range(12):
        face = rng.choice(len(faces), size=140000, p=area / area.sum())
        u, v = rng.random((2, len(face)))
        reflect = u + v > 1
        u[reflect], v[reflect] = 1 - u[reflect], 1 - v[reflect]
        w = np.stack((1 - u - v, u, v), axis=1)[:, :, None]
        points.append((tri[face] * w).sum(1))
        coords = ((uv[faces[face]] * w).sum(1) % 1) * image.shape[1::-1]
        colors.append(image[coords[:, 1].astype(int), coords[:, 0].astype(int)])
    extent = np.ptp(verts, axis=0)
    size = extent * (size[1] / extent[1])
    points = np.clip((np.vstack(points) - verts.min(0)) / extent, 0, 1)
    colors = np.vstack(colors)
    # Giants' leaves came out much darker than the ordinary trees' (Matt, 2026-12-10:
    # lighten them slightly so they do not clash): lift the green samples only, and take a little of the colour out.
    lift = LEAF_LIFT.get(Path(str(source)).stem, 1.0)
    if lift != 1.0:
        c = colors[:, :3].astype(float)
        leaf = (c[:, 1] > c[:, 0]) & (c[:, 1] > c[:, 2])
        grey = c[leaf].mean(axis=1, keepdims=True)
        c[leaf] = np.clip((c[leaf] * 0.85 + grey * 0.15) * lift + np.array([6.0, 4.0, 0.0]), 0, 255)
        colors = colors.copy()
        colors[:, :3] = c.astype(colors.dtype)
    # A giant tree is three times the height: a bigger picture per layer.
    tile = 320 if size[1] > 12 else 192
    atlas = np.zeros((tile * 3, tile * 4, 4), dtype=np.uint8)
    rows, indices, distant = [], [], []
    for direction, (horizontal, vertical, depth) in enumerate([(0, 1, 2), (2, 1, 0), (0, 2, 1)]):
        for layer in range(4):
            selection = np.where(np.minimum((points[:, depth] * 4).astype(int), 3) == layer)[0]
            # Nearer samples overwrite farther ones within this depth slice.
            order = selection[np.argsort(points[selection, depth])]
            x = np.rint(2 + points[order, horizontal] * (tile - 5)).astype(int)
            y = np.rint(2 + (1 - points[order, vertical]) * (tile - 5)).astype(int)
            patch = atlas[direction * tile : (direction + 1) * tile, layer * tile : (layer + 1) * tile]
            patch[y, x, :3], patch[y, x, 3] = colors[order], 255
            near = distance_transform_edt(patch[:, :, 3] == 0, return_distances=False, return_indices=True)
            patch[:, :, :3] = patch[near[0], near[1], :3]
            # Bend each layer towards its sampled surface. The trunk and narrow
            # branches then occupy their actual depth even in oblique views.
            grid = 6
            z_image = np.zeros((tile, tile))
            z_image[y, x] = points[order, depth]
            z_image = z_image[near[0], near[1]]
            start = len(rows)
            for j in range(grid + 1):
                for i in range(grid + 1):
                    a, b = i / grid, j / grid
                    cx, cy = round(2 + a * (tile - 5)), round(2 + (1 - b) * (tile - 5))
                    radius = tile // (2 * grid)
                    block = z_image[
                        max(0, cy - radius) : cy + radius + 1, max(0, cx - radius) : cx + radius + 1
                    ]
                    unit = np.zeros(3)
                    unit[[horizontal, vertical, depth]] = a, b, np.median(block)
                    pos = (unit - [0.5, 0, 0.5]) * size
                    normal = unit - [0.5, 0.35, 0.5]
                    if size[1] > 12:
                        # A giant: its bare trunk faces sideways (an upward normal
                        # lit it sky blue), its crown is a ball high up.
                        normal = (unit - [0.5, 0.78, 0.5]) * size
                        if b < 0.55:
                            normal[1] = 0
                    normal /= max(np.linalg.norm(normal), 0.001)
                    tex = [
                        (layer * tile + 2.5 + a * (tile - 5)) / (4 * tile),
                        (direction * tile + 2.5 + (1 - b) * (tile - 5)) / (3 * tile),
                    ]
                    rows.append([*pos, *normal, *tex])
            # Both detail levels sample the same texture. Distant trees use a
            # two-by-two grid per depth slice to reduce instanced triangles.
            for step, target in [(1, indices), (3, distant)]:
                for j in range(0, grid, step):
                    for i in range(0, grid, step):
                        block = patch[
                            (grid - j - step) * tile // grid : (grid - j) * tile // grid,
                            i * tile // grid : (i + step) * tile // grid,
                            3,
                        ]
                        if np.any(block):
                            a = start + j * (grid + 1) + i
                            b = a + step
                            c = b + step * (grid + 1)
                            d = a + step * (grid + 1)
                            target.extend([a, b, c, a, c, d])
    name = source.stem
    if name.startswith("cycad_"):
        atlas = add_cycad_fronds(source, atlas, rows, indices, distant, size)
    Image.fromarray(atlas).save(output / (name + ".png"), optimize=True)
    source.with_suffix(".json").write_text(
        json.dumps(
            {
                "vertices": rows,
                "indices": indices,
                "lod": distant,
                "error": float(size[1]) * 0.009,
                "texture": name,
                "tree": True,
            }
        )
    )
