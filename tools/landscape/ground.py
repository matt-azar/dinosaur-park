"""Build one ground-cover atlas and three low-poly rocks from the generated sources."""

import argparse
import io
import json
import sys
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt, gaussian_filter
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh

TILE, PAD = 256, 6
ROCKS = ("river_stone", "basalt", "sandstone")


def grass_blades(seed, clumps):
    # Several open fans with separate roots leave the terrain visible between blades.
    rng = np.random.default_rng(seed)
    size = TILE * 3
    image = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(image)
    for cx in np.linspace(0.16, 0.84, clumps):
        for _ in range(8):
            root = cx + rng.uniform(-0.04, 0.04)
            lean = rng.uniform(-0.20, 0.20)
            height = rng.uniform(0.40, 0.92)
            width = rng.uniform(0.009, 0.017)
            light = rng.uniform(0.87, 1.09)
            t = np.linspace(0, 1, 7)
            x = root + lean * t**1.5
            y = 0.97 - height * t + abs(lean) * t**3
            radius = width * (1 - t) ** 0.72
            left = list(zip((x - radius) * size, y * size))
            right = list(zip((x + radius) * size, y * size))
            for j in range(len(t) - 1):
                rgb = (np.array([90, 119, 55]) + np.array([40, 37, 22]) * t[j]) * light
                draw.polygon(
                    [left[j], right[j], right[j + 1], left[j + 1]], fill=tuple(rgb.astype(int)) + (255,)
                )
    return image.resize((TILE, TILE), Image.Resampling.LANCZOS)


def pad_cutout(tile):
    # Extend leaf colours into transparent texels before mipmaps are generated.
    data = np.array(tile)
    nearest = distance_transform_edt(data[:, :, 3] < 16, return_indices=True, return_distances=False)
    data[:, :, :3] = data[nearest[0], nearest[1], :3]
    return Image.fromarray(data)


def plants(reference):
    image = Image.open(reference).convert("RGB")
    w, h = image.size
    atlas = Image.new("RGBA", (4 * TILE, 2 * TILE))
    for i in (0, 1, 3):
        x, y = i % 2 * w // 2, i // 2 * h // 2
        rgb = np.asarray(image.crop((x, y, x + w // 2, y + h // 2))).astype(float)
        # Chromatic foliage survives even where a fine leaf meets the white backdrop.
        opacity = np.clip(np.maximum(rgb.max(2) - rgb.min(2) - 7, 155 - rgb.min(2)) / 32, 0, 1)
        # Estimate partial leaf coverage against the paper so fine blades do not
        # acquire a bright rim at guest height or in the smaller mip levels.
        opacity = np.minimum(opacity, np.clip((247 - rgb.min(2)) / 165, 0, 1))
        mask = opacity > 0.15
        yy, xx = np.where(mask)
        # Remove the white matte on antialiased edges before making mipmaps.
        rgb = (rgb - (1 - opacity[:, :, None]) * 247) / np.maximum(opacity[:, :, None], 0.001)
        # The original reference is studio lit. Compress the contrast and bring
        # the retained understory into the same olive range as the terrain.
        lum = np.clip(rgb, 0, 255) @ [0.28, 0.57, 0.15]
        rgb = np.clip(rgb - lum[:, :, None], -40, 40) * 0.40 + (35 + 0.45 * lum[:, :, None])
        rgb *= [0.93, 1.0, 0.79]
        raw = np.dstack((np.clip(rgb, 0, 255), (opacity * 255))).astype(np.uint8)
        plant = Image.fromarray(raw).crop((xx.min(), yy.min(), xx.max() + 1, yy.max() + 1))
        plant.thumbnail((TILE - 2 * PAD, TILE - 2 * PAD), Image.Resampling.LANCZOS)
        tile = Image.new("RGBA", (TILE, TILE))
        tile.paste(plant, ((TILE - plant.width) // 2, TILE - PAD - plant.height))
        atlas.paste(pad_cutout(tile), (i * TILE, 0))
    atlas.paste(pad_cutout(grass_blades(77, 4)), (2 * TILE, 0))
    atlas.paste(pad_cutout(grass_blades(146, 3)), (3 * TILE, TILE))
    return atlas


def rays(u, v):
    lon = (u - 0.5) * 2 * np.pi
    lat = (0.5 - v) * np.pi
    return np.stack((np.cos(lat) * np.sin(lon), np.sin(lat), np.cos(lat) * np.cos(lon)), axis=-1)


def bake_rock(path, slot, atlas):
    doc, verts, _, uv, indices, images = read_mesh(path)
    prim = doc["meshes"][0]["primitives"][0]
    mat = doc["materials"][prim.get("material", 0)]["pbrMetallicRoughness"]
    src = doc["textures"][mat["baseColorTexture"]["index"]]["source"]
    texture = np.asarray(Image.open(io.BytesIO(images[src])).convert("RGB"))
    faces = indices.reshape(-1, 3)
    tris = verts[faces]
    area = np.linalg.norm(np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0]), axis=1)
    rng = np.random.default_rng(826 + slot)
    face = rng.choice(len(faces), size=450000, p=area / area.sum())
    b, c = rng.random((2, len(face)))
    outside = b + c > 1
    b[outside], c[outside] = 1 - b[outside], 1 - c[outside]
    weights = np.stack((1 - b - c, b, c), axis=-1)[:, :, None]
    centre = (verts.min(0) + verts.max(0)) * 0.5
    points = (tris[face] * weights).sum(1) - centre
    radii = np.linalg.norm(points, axis=1)
    tree = cKDTree(points / np.maximum(radii[:, None], 1e-8))
    tex_uv = np.clip((uv[faces[face]] * weights).sum(1), 0, 0.999999) * texture.shape[1::-1]
    colors = texture[tex_uv[:, 1].astype(int), tex_uv[:, 0].astype(int)]

    # Reproject the dense model's material to a single spherical unwrap.
    inner = TILE - 2 * PAD
    y, x = np.mgrid[0:inner, 0:inner]
    _, near = tree.query(rays((x + 0.5) / inner, (y + 0.5) / inner), k=4)
    tile = colors[near].mean(axis=2)
    # Remove broad source illumination before the park sun lights the stone.
    # Preserve grain and strata with a bounded contrast, including at the wrap seam.
    lum = tile @ [0.28, 0.57, 0.15]
    broad = gaussian_filter(lum, sigma=11, mode=("nearest", "wrap"))
    grain = np.clip(lum - broad, -38, 38) * 0.42
    strata = np.clip(broad - np.median(broad), -50, 50) * 0.22
    tones = ((117, 119, 117), (96, 101, 101), (121, 113, 101))
    tile = np.rint(tones[slot] + (grain + strata)[:, :, None]).astype(np.uint8)
    tile = np.pad(tile, ((PAD, PAD), (0, 0), (0, 0)), mode="edge")
    tile = np.pad(tile, ((0, 0), (PAD, PAD), (0, 0)), mode="wrap")
    atlas.paste(Image.fromarray(tile).convert("RGBA"), (slot * TILE, TILE))

    sides, rings = 10, 5
    rows = []
    for j in range(rings + 1):
        for i in range(sides + 1):
            u, v = i / sides, j / rings
            direction = rays(u, v)
            _, nn = tree.query(direction, k=24)
            p = direction * np.median(radii[nn])
            rows.append(
                [*p, (slot * TILE + PAD + u * inner) / (4 * TILE), (TILE + PAD + v * inner) / (2 * TILE)]
            )
    rows = np.asarray(rows)
    pos = rows[:, :3]
    extent = np.ptp(pos, axis=0)
    pos[:, [0, 2]] -= (pos.max(0) + pos.min(0))[[0, 2]] * 0.5
    pos[:, 1] -= pos[:, 1].min()
    pos /= max(extent[0], extent[2])
    idx = []
    for j in range(rings):
        for i in range(sides):
            a = j * (sides + 1) + i
            b, c, d = a + 1, a + sides + 2, a + sides + 1
            if j > 0:
                idx.append([a, b, c])
            if j < rings - 1:
                idx.append([a, c, d])
    # Godot uses clockwise front faces. Winding is verified against the centre.
    idx = np.asarray(idx)
    tri = pos[idx]
    normals = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    wrong = (normals * (tri.mean(1) - pos.mean(0))).sum(1) > 0
    idx[wrong] = idx[wrong, ::-1]
    tri = pos[idx]
    normals = np.cross(tri[:, 2] - tri[:, 0], tri[:, 1] - tri[:, 0])
    # Smooth across the unwrap seam and duplicated pole vertices.
    smooth = {}
    for ids, n in zip(idx, normals):
        for a in ids:
            key = tuple(pos[a].round(6))
            smooth[key] = smooth.get(key, 0) + n
    normals = np.array([smooth.get(tuple(p.round(6)), np.array([0.0, 1.0, 0.0])) for p in pos])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-8)
    return {
        "vertices": np.column_stack((pos, normals, rows[:, 3:])).round(6).tolist(),
        "indices": idx.ravel().tolist(),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    args = parser.parse_args()
    atlas = plants(args.sources / "refs" / "understory.jpg")
    rocks = [bake_rock(args.sources / (name + ".glb"), i, atlas) for i, name in enumerate(ROCKS)]
    atlas.save("assets/environment/ground_details.png", optimize=True)
    (args.sources / "rocks.json").write_text(json.dumps(rocks, separators=(",", ":")))
