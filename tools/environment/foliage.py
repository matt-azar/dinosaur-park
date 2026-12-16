"""Bake depth layers from the dense, textured tree meshes."""

import io
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh


LEAF_LIFT = {"giant_a": 1.42, "giant_b": 1.32}


# Original crown extents in meters from the trunk (-X, +X, -Z, +Z).
# ParkVisuals derives both the far quad and chunk culling bounds from these.
CROWNS = {
    "conifer_a": (2.4061, 2.4061, 2.1690, 2.1690),
    "conifer_b": (2.2043, 2.2043, 2.2214, 2.2214),
    "conifer_c": (0.9, 0.9, 0.9, 0.9),
    "cycad_a": (1.7758, 1.6242, 1.7000, 1.7000),
    "cycad_b": (1.8340, 1.9028, 1.1776, 1.4608),
    "broadleaf_a": (3.2156, 3.2156, 2.6894, 2.6894),
    "broadleaf_b": (1.9427, 1.9427, 2.2441, 2.2441),
    "broadleaf_c": (2.4, 2.4, 2.3, 2.3),
}


def crown_strokes(source, tile):
    # The mesh generator smooths the brushwork into solid lobes. Recover the
    # painted leaf values from the reference, excluding bark and background.
    picture = Image.open(source.parent / "refs" / (source.stem + ".jpg")).convert("RGB")
    r, g, b = np.asarray(picture, dtype=float).transpose(2, 0, 1)
    leaves = (g > r + 5) & (g > b + 2)
    coverage = leaves.mean()
    if not coverage:
        raise ValueError(f"{source.stem}: no green leaves in reference {picture.size}")
    print(f"{source.stem}: {coverage:.2%} leaf coverage in reference")
    if coverage < 0.01:
        print(f"WARNING {source.stem}: check sparse leaf mask before packing", file=sys.stderr)
    y, x = np.where(leaves)
    crop = np.s_[y.min() : y.max() + 1, x.min() : x.max() + 1]
    mask = leaves[crop]
    near = distance_transform_edt(~mask, return_distances=False, return_indices=True)
    paint = g[crop][near[0], near[1]]
    # Remove broad lighting gradients so the sun can move across the crown.
    paint -= gaussian_filter(paint, 20)
    return np.asarray(Image.fromarray(paint.astype(np.float32)).resize((tile, tile), Image.Resampling.LANCZOS))


def clearance(source, atlas, size, center):
    """Show the two vertical stacks face on, with a path in each neighboring cell."""
    tile = atlas.width // 4
    # Game.CELL is 2 m. For a centered tree each adjacent path spans 1 to 3 m.
    # ParkVisuals.tree_spot can offset the trunk by 0.5 m. Show that margin too.
    scale = 440 / max(size[1], size[0] * 1.1, size[2] * 1.1, 6.5)
    sheet = Image.new("RGB", (960, 510), "#f8f3e7")
    draw = ImageDraw.Draw(sheet)
    for direction, axis in enumerate((0, 2)):
        x = 240 + 480 * direction
        draw.text((x, 12), f"{source.stem}    {'XZ'[direction]} span {size[axis]:.2f} m",
                  fill="#25383a", anchor="mt")
        face = Image.new("RGBA", (tile, tile))
        y = direction * tile
        for i in range(4):
            face.alpha_composite(atlas.crop((i * tile, y, (i + 1) * tile, y + tile)))
        face = face.crop((2, 2, tile - 2, tile - 2)).resize(
            (round(scale * size[axis]), round(scale * size[1])))
        sheet.paste(face, (x - round(center[axis] * face.width), 470 - face.height), face)
        eye = 470 - round(1.65 * scale)  # Player.EYE
        for side in (-1, 1):
            edge = x + side * round(scale)
            outer = x + side * round(3 * scale)
            draw.line([(edge, 470), (outer, 470)], fill="#56534d", width=5)
            draw.line([(edge, 470), (edge, eye), (outer, eye)], fill="#a23720", width=2)
            margin = x + side * round(scale * 0.5)
            draw.line([(margin, 470), (margin, eye)], fill="#bd8333", width=2)
    draw.text((480, 492), "Path 1-3 m from trunk    Red: 1.65 m eye height    Gold: closest cell edge with trunk offset",
              fill="#25383a", anchor="mm")
    sheet.save(source.with_suffix(".clearance.png"))


def tree_layers(source, size):
    name = source.stem
    ordinary = name in CROWNS
    cypress = name == "conifer_c"
    sequoia = name == "giant_c"
    painted = ordinary or sequoia
    tile = 160 if ordinary else 320
    if painted:
        strokes = crown_strokes(source, tile)
        if name == "broadleaf_c":
            # Let the long strokes show through the merged texture mipmaps.
            strokes = strokes * 2.4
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
    if ordinary:
        # Center the actual stem, even under a lopsided crown. Fit each side
        # to the installed bounds so distant quads and chunk visibility agree.
        base = points[points[:, 1] < 0.04]
        left, right, back, front = CROWNS[name]
        size = np.array([left + right, size[1], back + front])
        center = np.array([left, 0, back]) / size
        for axis in (0, 2):
            root = np.median(base[:, axis])
            assert 0 < root < 1
            points[:, axis] = np.interp(points[:, axis], [0, root, 1], [0, center[axis], 1])
    else:
        center = np.array([0.5, 0, 0.5])
    if name == "broadleaf_c":
        # The willow mesh cuts the hanging sprays off level with the fork.
        # Drop the outer tips toward the ground, keeping the trunk and
        # the top of the dome where they were.
        radius = np.hypot(points[:, 0] - center[0], points[:, 2] - center[2])
        drape = np.clip((radius - 0.18) / 0.26, 0, 1)
        points[:, 1] -= drape * np.interp(points[:, 1], [0, 0.36, 0.55, 1], [0, 0.14, 0.10, 0])
    if cypress:
        # The mesh flares into a flat collar just above the trunk. Taper
        # that ring into the lowest sprays of the narrow crown.
        scale = np.interp(points[:, 1], [0.07, 0.085, 0.11, 0.12], [1, 0.54, 0.7, 1])
        for axis in (0, 2):
            points[:, axis] = 0.5 + scale * (points[:, axis] - 0.5)
    colors = np.vstack(colors)
    # Giants' leaves came out much darker than the ordinary trees' (Matt, 2026-12-10:
    # lighten them slightly so they do not clash): lift the green samples only, and take a little of the color out.
    lift = LEAF_LIFT.get(name, 1.0)
    if painted:
        # The painted references skew blue beside the giants. Bring green
        # samples toward moss and leaf while retaining the painted values,
        # warm bark, cones and blossoms. Browsing also keys off green.
        r, g, b = colors.T
        leaf = (g > r) & (g > b)
        if sequoia or cypress:
            # These needles skew blue enough to escape the browsing mask.
            leaf = (g > r) & (g * 1.2 > b)
        value = np.clip(g[leaf] * 0.78, 34, 220)
        moss = value[:, None] * [0.76, 1.0, 0.49]
        colors[leaf] = 0.18 * colors[leaf] + 0.82 * moss
        if sequoia:
            # Raise the forks with the sprays, leaving the root flare
            # intact. New growth reaches just above the broken leader.
            points[:, 1] = np.interp(points[:, 1], [0.0, 0.1, 0.5, 0.91, 1], [0.0, 0.1, 0.63, 0.93, 0.96])
            # Interleave shorter sprays between the tiers in 3D, before
            # slicing. Only duplicate needles so browsing exposes bare limbs.
            # Exclude stray green flecks on the broken end of the leader.
            shoots = leaf & (points[:, 1] < 0.93)
            needles = points[shoots]
            sprays = []
            for turn, scale, rise in [(1, 0.94, 0.03), (-1, 0.78, 0.053)]:
                spray = needles.copy()
                spray[:, 0] = 0.5 + turn * scale * (needles[:, 2] - 0.5)
                spray[:, 2] = 0.5 - turn * scale * (needles[:, 0] - 0.5)
                # Bend the tallest shoot across the broken leader.
                if turn == -1:
                    spray[:, 0] += np.interp(needles[:, 1], [0.84, 0.93], [0, 0.12])
                # Let the tips hang lower than the shoots beside the leader.
                radius = np.hypot(spray[:, 0] - 0.5, spray[:, 2] - 0.5)
                spray[:, 1] += rise * (1 - 1.35 * radius)
                sprays.append(spray)
            points = np.vstack([points, *sprays])
            points[:, 1] /= points[:, 1].max()
            colors = np.vstack([colors] + [colors[shoots]] * len(sprays))
    elif lift != 1.0:
        c = colors[:, :3].astype(float)
        leaf = (c[:, 1] > c[:, 0]) & (c[:, 1] > c[:, 2])
        gray = c[leaf].mean(axis=1, keepdims=True)
        c[leaf] = np.clip((c[leaf] * 0.85 + gray * 0.15) * lift + np.array([6.0, 4.0, 0.0]), 0, 255)
        colors = colors.copy()
        colors[:, :3] = c.astype(colors.dtype)
    atlas = np.zeros((tile * 3, tile * 4, 4), dtype=np.uint8)
    rows, indices, distant = [], [], []
    for direction, (horizontal, vertical, depth) in enumerate([(0, 1, 2), (2, 1, 0), (0, 2, 1)]):
        for layer in range(4):
            # The lowest horizontal slice sees the bare trunk end-on.
            # Projecting it over a whole cell can stretch it into a spike.
            # On the sequoia the entire lower half is bare trunk.
            if painted and depth == 1 and layer < (2 if sequoia else 1):
                continue
            selection = np.where(np.minimum((points[:, depth] * 4).astype(int), 3) == layer)[0]
            # Keep the outside surface of the crown on both sides of the tree.
            order = selection[np.argsort(points[selection, depth])]
            if painted and layer < 2:
                order = order[::-1]
            x = np.rint(2 + points[order, horizontal] * (tile - 5)).astype(int)
            y = np.rint(2 + (1 - points[order, vertical]) * (tile - 5)).astype(int)
            patch = atlas[direction * tile : (direction + 1) * tile, layer * tile : (layer + 1) * tile]
            patch[y, x, :3], patch[y, x, 3] = colors[order], 255
            if painted:
                # Offset the strokes between layers. Break up the hard cut
                # lines where the slice meets the edge of a crown.
                brush = np.roll(strokes, (layer * 29, direction * 43), axis=(0, 1))
                red, green, blue, alpha = patch.transpose(2, 0, 1)
                foliage = (green > red) & (green > blue) & (alpha > 0)
                edge = distance_transform_edt(foliage)
                alpha[foliage & (brush < -11 * edge)] = 0
                gain = np.clip(1 + brush[foliage] / 86, 0.62, 1.42)
                patch[foliage, :3] = np.minimum(patch[foliage, :3] * gain[:, None], 235)
            near = distance_transform_edt(patch[:, :, 3] == 0, return_distances=False, return_indices=True)
            patch[:, :, :3] = patch[near[0], near[1], :3]
            # Bend each layer toward its sampled surface. The trunk and narrow
            # branches then occupy their actual depth even in oblique views.
            # The cypress and sequoia need less depth detail from above.
            grid = 4 if (sequoia or cypress) and depth == 1 else 6
            z_image = np.zeros((tile, tile))
            z_image[y, x] = points[order, depth]
            z_image = z_image[near[0], near[1]]
            if sequoia and depth == 1 and layer == 2:
                # The upper sheet follows the crown all the way to its tip.
                # The lower slice intersects several tiers of boughs.
                # Soften the jumps between tiers to avoid sharp folds.
                median = np.median(points[selection, depth])
                # Keep gaps where the boughs sit far from this sheet.
                patch[np.abs(z_image - median) > 0.085, 3] = 0
                z_image = median + 0.36 * (z_image - median)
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
                    # Follow the outer sprays on the top sheet so the
                    # upright slices do not stick up through the canopy.
                    surface = np.percentile(block, 85) if sequoia and depth == 1 and layer == 3 else np.median(block)
                    unit[[horizontal, vertical, depth]] = a, b, surface
                    if ordinary and depth != 1 and layer in (1, 2) and b <= (0 if cypress else 1 / grid):
                        # Keep the stem together below low spreading branches.
                        unit[depth] = center[depth] + (unit[depth] - center[depth]) * 0.25
                    pos = (unit - center) * size
                    # Keep the trunk lit from the side. A low crown needs
                    # outward normals well below the giants' high branches.
                    normal = (unit - center - [0, 0.58 if ordinary else 0.78, 0]) * size
                    if (ordinary and unit[1] < 0.42) or (not ordinary and b < 0.55):
                        normal[1] = 0
                    if ordinary and np.linalg.norm(normal) < 0.001:
                        normal[depth] = 1 if layer >= 2 else -1
                    normal /= max(np.linalg.norm(normal), 0.001)
                    tex = [
                        (layer * tile + 2.5 + a * (tile - 5)) / (4 * tile),
                        (direction * tile + 2.5 + (1 - b) * (tile - 5)) / (3 * tile),
                    ]
                    rows.append([*pos, *normal, *tex])
            # Both detail levels sample the same texture. Distant trees use a
            # two-by-two grid per depth slice to reduce instanced triangles.
            for step, target in [(1, indices), (grid // 2, distant)]:
                for j in range(0, grid, step):
                    for i in range(0, grid, step):
                        block = patch[
                            (grid - j - step) * tile // grid : (grid - j) * tile // grid,
                            i * tile // grid : (i + step) * tile // grid,
                            3,
                        ]
                        # A few stray needle samples do not need a whole quad.
                        if np.count_nonzero(block) >= (12 if sequoia else 1):
                            a = start + j * (grid + 1) + i
                            b = a + step
                            c = b + step * (grid + 1)
                            d = a + step * (grid + 1)
                            target.extend([a, b, c, a, c, d])
    image = Image.fromarray(atlas)
    clearance(source, image, size, center)
    return image, rows, indices, distant


def build_tree(source, output, size, budget):
    name = source.stem
    atlas, rows, indices, distant = tree_layers(source, size)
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
                "budget": {"near": 3 * budget, "far": budget, "pixels": atlas.width},
            }
        )
    )
