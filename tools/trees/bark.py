"""Tile the painted barks of the three giant trees and derive their relief.

    uv run --with numpy --with pillow --with scipy python tools/trees/bark.py

Reads textures/bark_*.jpg and writes environment/giant_<x>_bark.png (color) and
giant_<x>_bark_normal.png beside the giants' atlases. near_trees.zig wraps them
round the modeled trunks.
"""

from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/standalone/environment"
# Painting, the part of it to use (left, top, right, bottom), the mean color
# to grade it to (near each atlas's own painted trunk, so the trunk keeps its
# color as it turns into the distant tree), the depth of the relief and the
# share of the painting's contrast to keep.
BARKS = {
    "giant_a": ("araucaria", (200, 0, 770, 1024), (108, 95, 84), 1.4, 0.68),
    "giant_b": ("redwood", (0, 0, 1024, 1024), (100, 63, 48), 2.0, 1.0),
    "giant_c": ("sequoia", (0, 0, 1024, 1024), (122, 78, 55), 2.4, 1.0),
}
SIZE = 1024
OVERLAP = 240


def seam(cost):
    """Column of the cheapest top-to-bottom cut in each row."""
    total = cost.copy()
    for y in range(1, len(total)):
        up = np.pad(total[y - 1], 1, constant_values=np.inf)
        total[y] += np.minimum(np.minimum(up[:-2], up[1:-1]), up[2:])
    path = [int(total[-1].argmin())]
    for y in range(len(total) - 2, -1, -1):
        x = path[-1]
        low = max(0, x - 1)
        path.append(low + int(total[y, low : x + 2].argmin()))
    return np.array(path[::-1])


def wrap(rgb):
    """Make the left and right edges meet along a cut through similar paint."""
    n = OVERLAP
    left, right = rgb[:, :n], rgb[:, -n:]
    cut = seam(((left - right) ** 2).sum(2))
    keep = np.clip((np.arange(n)[None] - cut[:, None]) / 14 + 0.5, 0, 1)[..., None]
    out = rgb[:, :-n].copy()
    out[:, :n] = right * (1 - keep) + left * keep
    return out


def main():
    for key, (name, box, mean, depth, contrast) in BARKS.items():
        picture = Image.open(ROOT / f"tools/trees/textures/bark_{name}.jpg").convert("RGB").crop(box)
        rgb = np.asarray(picture, dtype=np.float32)
        rgb = wrap(wrap(rgb).transpose(1, 0, 2)).transpose(1, 0, 2)
        # Take out broad light and dark patches, which would repeat visibly.
        level = rgb.mean(2)
        broad = gaussian_filter(level, 90, mode="wrap")
        rgb *= (level.mean() / broad)[..., None] ** 0.7
        average = rgb.reshape(-1, 3).mean(0)
        rgb = average + (rgb - average) * contrast
        rgb *= np.array(mean) / average
        picture = Image.fromarray(rgb.clip(0, 255).astype(np.uint8)).resize((SIZE, SIZE), Image.Resampling.LANCZOS)
        picture.save(OUT / f"{key}_bark.png")
        # Dark paint is a furrow. Broad shape and fine grain both count.
        height = np.asarray(picture.convert("L").resize((SIZE // 2, SIZE // 2)), dtype=np.float32) / 255
        height = 0.55 * gaussian_filter(height, 1, mode="wrap") + 1.6 * gaussian_filter(height, 5, mode="wrap")
        dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * depth * 4
        dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * depth * 4
        normal = np.dstack([-dx, -dy, np.ones_like(dx)])
        normal /= np.linalg.norm(normal, axis=2, keepdims=True)
        Image.fromarray(((normal * 0.5 + 0.5) * 255).round().astype(np.uint8)).save(OUT / f"{key}_bark_normal.png")
        print(key, picture.size)


if __name__ == "__main__":
    main()
