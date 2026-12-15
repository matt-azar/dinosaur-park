"""Bake ordinary trees from painted sprays and giants from dense surface samples."""

import io
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh


LEAF_LIFT = {"giant_a": 1.42, "giant_b": 1.32}


# Use the merged layer at its native size. One bark strip and two different
# sprays replace twelve views of the whole tree competing for 512 pixels.
SIDE = 512
BARK = 128
UP = np.array([0.0, 1.0, 0.0])


def paint_tree(kind, rng):
    scale = 3
    atlas = Image.new("RGBA", (SIDE * scale, SIDE * scale))
    pen = ImageDraw.Draw(atlas)

    def stroke(points, color):
        pen.polygon([(round(x * scale), round(y * scale)) for x, y in points], fill=color)

    bark = ["#483839", "#5b4133", "#76563c", "#896749", "#a08059"]
    pen.rectangle((0, 0, BARK * scale - 1, SIDE * scale - 1), fill=bark[1])
    if kind == "cycad":
        # Overlapping shields where old fronds have fallen away.
        for row in range(-1, 26):
            for x in range(5 * (row % 2), BARK, 10):
                y = row * 21 + rng.uniform(-2, 2)
                stroke([(x - 5, y), (x, y - 9), (x + 5, y), (x, y + 13)], bark[0])
                stroke([(x - 4, y), (x, y - 8), (x + 4, y), (x, y + 7)], bark[rng.integers(2, 4)])
                stroke([(x - 4, y), (x, y - 7), (x + 3, y - 1), (x, y - 3)], bark[4])
    else:
        for _ in range(380):
            x, y = rng.uniform(0, BARK), rng.uniform(-80, SIDE)
            w, h = rng.uniform(1, 6), rng.uniform(15, 115)
            bend = rng.uniform(-4, 4)
            stroke(
                [(x, y), (x + w + bend, y + h * 0.4), (x + 1, y + h), (x + bend, y + h * 0.55)],
                bark[rng.choice(5, p=[0.26, 0.24, 0.32, 0.14, 0.04])],
            )

    # Root to tip, with a fold along each midrib. Work in atlas pixels.
    greens = ["#244e44", "#335f47", "#426f47", "#5a8146", "#799748", "#9aab58"]

    def blade(x, y, dx, dy, width, tone):
        side = width / np.hypot(dx, dy)
        mid = (x + 0.44 * dx, y + 0.44 * dy)
        for sign in (-1, 1):
            a, b = sign * dy * side, -sign * dx * side
            stroke(
                [
                    (x, y),
                    (mid[0] + a, mid[1] + b),
                    (x + 0.77 * dx + 0.6 * a, y + 0.77 * dy + 0.6 * b),
                    (x + dx, y + dy),
                ],
                greens[tone + (sign == 1)],
            )

    for layer in range(2):
        y = 128 + layer * 256
        stroke([(138, y - 6), (495, y - 1), (495, y + 1), (138, y + 6)], bark[2])
        stroke([(138, y - 4), (489, y), (138, y)], bark[4])
        if kind == "cycad":
            for t in np.linspace(0.965, 0.06, 32):
                length = 110 * np.sin(np.pi * t) ** 0.65
                for sign in (-1, 1):
                    blade(
                        138 + 312 * t,
                        y,
                        27 + 35 * t,
                        sign * length * rng.uniform(0.88, 1),
                        5.5,
                        int(1.0 + t * 2.0 + rng.uniform(0, 1)),
                    )
            continue
        broad = kind == "broadleaf"
        # Short sprays along the sides of the limb. Draw the inner growth
        # first so the lighter leaf tips overlap it.
        for t in np.linspace(0.12, 0.91, 11):
            for sign in (-1, 1):
                x = 138 + t * 312
                span = 80 * np.sin(np.pi * t) ** 0.55 * rng.uniform(0.74, 1.08)
                dx = rng.uniform(31, 55)
                blade(x, y, dx, sign * span, 14, 0)
                for u in np.linspace(0.06, 1, 7 if broad else 14):
                    for side in (-1, 1):
                        angle = sign * (0.86 + side * rng.uniform(0.5, 1.1))
                        length = rng.uniform(19, 38) if broad else rng.uniform(18, 32)
                        tone = int(0.25 + 1.4 * t + 1.6 * u + rng.uniform(0, 1) + 0.4 * layer)
                        blade(
                            x + dx * u,
                            y + sign * span * u,
                            np.cos(angle) * length,
                            np.sin(angle) * length,
                            rng.uniform(8, 14) if broad else rng.uniform(2, 4),
                            min(4, tone),
                        )

    pixels = np.array(atlas.resize((SIDE, SIDE), Image.Resampling.BOX))
    near = distance_transform_edt(pixels[:, :, 3] == 0, return_distances=False, return_indices=True)
    pixels[:, :, :3] = pixels[near[0], near[1], :3]
    return Image.fromarray(pixels)


def radial(angle):
    return np.array([np.cos(angle), 0.0, np.sin(angle)])


def ordinary_tree(name, height):
    kind, variant = name.split("_")
    second = variant == "b"
    rng = np.random.default_rng(427 + int(second))
    rows, indices, distant = [], [], []

    def vertex(point, normal, x, y):
        rows.append([*point, *(normal / np.linalg.norm(normal)), x / SIDE, y / SIDE])

    def grid(start, width, length, across, along, target):
        for j in range(0, length, along):
            for i in range(0, width, across):
                a = start + j * (width + 1) + i
                b = a + along * (width + 1)
                target.extend([a, a + across, b + across, a, b + across, b])

    def wood(path, radii, sides=8):
        start = len(rows)
        axis = path[-1] - path[0]
        axis /= np.linalg.norm(axis)
        side = np.cross(axis, [0, 0, 1] if abs(axis[2]) < 0.9 else [1, 0, 0])
        side /= np.linalg.norm(side)
        forward = np.cross(axis, side)
        steps = len(path) - 1
        for j, (center, radius) in enumerate(zip(path, radii)):
            for i in range(sides + 1):
                a = i * 2 * np.pi / sides
                n = np.cos(a) * side + np.sin(a) * forward
                flare = 1 + 0.28 * (i % 2) if j == 0 and sides == 8 and kind != "cycad" else 1
                vertex(center + radius * flare * n, n, 5 + 115 * i / sides, 506 - 500 * j / steps)
        # Close the cut under the rosette, visible from the strategy camera.
        top = start + steps * (sides + 1)
        for i in range(1, sides - 1):
            indices.extend([top, top + i, top + i + 1])
        grid(start, sides, steps, 1, 1, indices)
        grid(start, sides, steps, 2 if sides == 8 else 1, 2, distant)

    def spray(root, angle, reach, rise, arch, width, fold, layer, keep=True):
        # A curved midrib and a pitched cross section. The lighting follows
        # the rounded mass, including on the underside seen from the path.
        start = len(rows)
        out, side = radial(angle), radial(angle + np.pi / 2)
        steps = 6 if kind == "cycad" else 4
        roll = rng.uniform(-0.35, 0.35)
        for j in range(steps + 1):
            t = j / steps
            arc = np.sin(np.pi * t)
            center = root + out * reach * t + UP * (rise * t + arch * arc)
            for s in (-1, 0, 1):
                p = center + side * s * width + UP * (roll * width * s - fold * abs(s) * arc)
                n = UP + out * (1.45 * t - 0.38) + side * (s * 0.85 - roll)
                vertex(p, n, 137 + 369 * t, 128 + layer * 256 + s * 124)
        grid(start, 2, steps, 1, 1, indices)
        if keep:
            if kind == "cycad":
                grid(start, 2, steps, 2, steps // 2, distant)
            else:
                # Retain the arch even when only four triangles remain.
                peak = start + 3 * (steps // 2) + 1
                end = start + 3 * steps
                for a, b in ((start, start + 2), (start + 2, end + 2), (end + 2, end), (end, start)):
                    distant.extend([a, b, peak])

    assert kind in ("cycad", "conifer", "broadleaf") and variant in ("a", "b")
    if kind == "cycad":
        fork = height * (0.37 if second else 0.56)
        wood([UP * y for y in (0, 0.16, fork * 0.48, fork * 0.86, fork)], [0.36, 0.31, 0.34, 0.29, 0.23])
        for sign in (-1, 1) if second else (0,):
            crown = UP * height * 0.61 + radial(0.1) * sign * 0.52
            wood([UP * fork * 0.8, (UP * fork + crown) * 0.5, crown], [0.23, 0.22, 0.18], 4)
            for ring, count in enumerate((7, 5, 4) if second else (10, 8, 5)):
                for k in range(count):
                    angle = (k + 0.37 * ring) * 2 * np.pi / count + sign + rng.uniform(-0.12, 0.12)
                    reach = (1.32 if second else 1.74) * (1 - 0.21 * ring)
                    spray(
                        crown,
                        angle,
                        reach * rng.uniform(0.88, 1.06),
                        -0.52 + 0.72 * ring + rng.uniform(-0.14, 0.14),
                        0.49,
                        0.31,
                        0.10,
                        k % 2,
                    )
    elif kind == "conifer":
        wood([UP * height * t for t in (0, 0.04, 0.31, 0.61, 0.95)], [0.29, 0.205, 0.17, 0.135, 0.04])
        # A spreading umbrella and a taller, tiered spire.
        count = 24 if second else 21
        for i in range(count):
            t = i / (count - 1)
            y = (0.30 + 0.65 * t**0.80) if second else (0.62 + 0.315 * t**0.68)
            reach = (2.15 if second else 2.25) * (1 - 0.70 * t ** (1.2 if second else 3))
            spray(
                UP * height * y,
                i * 2.4,
                reach * rng.uniform(0.86, 1.04),
                0.08 + t * 0.35 + rng.uniform(-0.15, 0.15),
                -0.17 + t * 0.43,
                0.63 * reach,
                0.29 * reach,
                i % 2,
                i % 6 != 2,
            )
    else:
        trunk = 0.21 if second else 0.32
        lean = radial(0.2) * (0.32 if second else -0.16)
        wood(
            [UP * height * t + lean * s for t, s in [(0, 0), (0.06, 0), (0.28, 1), (0.48, 0.4), (0.8, 1)]],
            [2 * trunk, 1.34 * trunk, trunk, 0.83 * trunk, 0.35 * trunk],
        )
        for i in range(6):
            t = i / 5
            angle = i * 2.4
            out = radial(angle)
            base = UP * height * (0.36 + t * 0.32) + lean * (0.75 - 0.30 * np.sin(np.pi * t))
            reach = (1.0 if second else 1.44) * (1 - 0.76 * t**2)
            fork = UP * height * (0.57 + t * 0.27) + out * reach + lean
            wood([base, (base + fork) * 0.5 + out * 0.24 - UP * 0.25, fork], [0.15, 0.109, 0.045], 3)
            for sign in (-1, 1):
                spray(
                    fork,
                    angle + sign * (0.86 if i < 4 else 1.98),
                    (1.32 if second else 1.64) * rng.uniform(0.84, 1.13),
                    rng.uniform(-0.04, 0.5),
                    0.69,
                    1.13 if second else 1.43,
                    0.40,
                    i % 2,
                    i % 3 != 0 or sign > 0,
                )
            # A smaller fan back across the fork fills the crown from above.
            spray(fork, angle + np.pi, 1.22 if second else 1.63, 0.4, 0.38, 1.04, 0.33, 1 - i % 2, i == 4)
    return paint_tree(kind, rng), rows, indices, distant


def giant_tree(source, size):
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
    # lighten them slightly so they do not clash): lift the green samples only, and take a little of the color out.
    lift = LEAF_LIFT.get(Path(str(source)).stem, 1.0)
    if lift != 1.0:
        c = colors[:, :3].astype(float)
        leaf = (c[:, 1] > c[:, 0]) & (c[:, 1] > c[:, 2])
        gray = c[leaf].mean(axis=1, keepdims=True)
        c[leaf] = np.clip((c[leaf] * 0.85 + gray * 0.15) * lift + np.array([6.0, 4.0, 0.0]), 0, 255)
        colors = colors.copy()
        colors[:, :3] = c.astype(colors.dtype)
    # A giant tree is three times the height: a bigger picture per layer.
    tile = 320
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
            # Bend each layer toward its sampled surface. The trunk and narrow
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
    return Image.fromarray(atlas), rows, indices, distant


def build_tree(source, output, size):
    name = source.stem
    if name.startswith("giant_"):
        atlas, rows, indices, distant = giant_tree(source, size)
    else:
        atlas, rows, indices, distant = ordinary_tree(name, size[1])
    atlas.save(output / (name + ".png"), optimize=True)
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
