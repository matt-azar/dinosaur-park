"""Bake orthographic albedo and object-space normal views of the installed trees."""

import argparse
import json
from pathlib import Path
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

KEYS = ("conifer_a", "conifer_c", "conifer_b", "cycad_a", "cycad_b", "broadleaf_a", "broadleaf_c", "broadleaf_b", "giant_a", "giant_c", "giant_b")
TILE, VIEWS = 128, 8
PITCHES = (0, 37.5, 75)
ART = Path("assets/environment")


def render(tile_size, vertices, faces, texture, yaw, elevation, supersample=False):
    if supersample:
        tile_size *= 2
    pos = vertices[:, :3]
    center = (pos.min(0) + pos.max(0)) / 2
    # Same bounding sphere and axes as the shared billboard in ParkVisuals.
    span = np.linalg.norm(np.ptp(pos, axis=0)) * 1.035
    s, c = np.sin(yaw), np.cos(yaw)
    se, ce = np.sin(elevation), np.cos(elevation)
    axes = np.array([[c, 0, -s], [-s * se, ce, -c * se], [s * ce, se, c * ce]])
    proj = (pos - center) @ axes.T
    proj[:, :2] = tile_size * (0.5 + proj[:, :2] * [1, -1] / span) - 0.5
    color = np.zeros((tile_size, tile_size, 4), np.uint8)
    normal = np.zeros((tile_size, tile_size, 3), np.uint8)
    depth = np.full((tile_size, tile_size), -np.inf)
    for idx in faces:
        tri = proj[idx]
        x0, y0 = np.maximum(0, np.ceil(tri[:, :2].min(0)).astype(int))
        x1, y1 = np.minimum(tile_size - 1, np.floor(tri[:, :2].max(0)).astype(int))
        if x1 < x0 or y1 < y0:
            continue
        a, b, c = tri
        ab, ac = b - a, c - a
        det = ab[0] * ac[1] - ab[1] * ac[0]
        if abs(det) < 1e-8:
            continue
        y, x = np.mgrid[y0 : y1 + 1, x0 : x1 + 1]
        u = ((x - a[0]) * ac[1] - (y - a[1]) * ac[0]) / det
        v = (ab[0] * (y - a[1]) - ab[1] * (x - a[0])) / det
        z = a[2] + u * ab[2] + v * ac[2]
        mask = (u >= 0) & (v >= 0) & (u + v <= 1) & (z > depth[y, x])
        weights = np.stack((1 - u[mask] - v[mask], u[mask], v[mask]), axis=-1)
        coords = np.clip(weights @ vertices[idx, 6:8], 0, 0.999999) * texture.shape[1::-1]
        samples = texture[coords[:, 1].astype(int), coords[:, 0].astype(int)]
        solid = samples[:, 3] >= 107
        yy, xx = y[mask][solid], x[mask][solid]
        depth[yy, xx] = z[mask][solid]
        color[yy, xx, :3] = samples[solid, :3]
        color[yy, xx, 3] = 255
        n = weights[solid] @ vertices[idx, 3:6]
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
        normal[yy, xx] = np.rint((n * 0.5 + 0.5) * 255).astype(np.uint8)
    if supersample:
        tile_size //= 2
        # Keep fractional coverage of fine leaf tips. Only covered samples
        # contribute color or normals. The shader normalizes after filtering.
        def blocks(values):
            return values.reshape(tile_size, 2, tile_size, 2, -1).sum(axis=(1, 3))

        count = blocks(color[:, :, 3] > 0)
        color = np.rint(blocks(color) / np.maximum(count, 1)).astype(np.uint8)
        color[:, :, 3] = np.rint(count[:, :, 0] * (255 / 4)).astype(np.uint8)
        normal = np.rint(blocks(normal) / np.maximum(count, 1)).astype(np.uint8)
    empty = color[:, :, 3] == 0
    near = distance_transform_edt(empty, return_distances=False, return_indices=True)
    color[:, :, :3] = color[near[0], near[1], :3]
    normal = normal[near[0], near[1]]
    return color, normal


def bake(folder):
    shape = (len(KEYS) * len(PITCHES) * TILE, VIEWS * TILE)
    rgba = np.empty((*shape, 4), np.uint8)
    normals = np.empty((*shape, 3), np.uint8)
    for i, key in enumerate(KEYS):
        data = json.loads((folder / (key + ".json")).read_text())
        vertices = np.array(data["vertices"])
        faces = np.asarray(data["indices"]).reshape(-1, 3)
        texture = np.asarray(Image.open(ART / (key + ".png")).convert("RGBA"))
        for j, angle in enumerate(PITCHES):
            y = (i * len(PITCHES) + j) * TILE
            for k in range(VIEWS):
                x = k * TILE
                rgba[y : y + TILE, x : x + TILE], normals[y : y + TILE, x : x + TILE] = render(
                    TILE, vertices, faces, texture, k * 2 * np.pi / VIEWS, np.deg2rad(angle),
                    supersample=not key.startswith("giant_"),
                )
    Image.fromarray(rgba).save(ART / "forest_views.png", optimize=True)
    Image.fromarray(normals).save(ART / "forest_normals.jpg", quality=90, subsampling=0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("export", type=Path)
    bake(parser.parse_args().export)
