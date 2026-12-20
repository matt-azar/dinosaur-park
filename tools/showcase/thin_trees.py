"""Thin the Showcase's tree patches (Matt, 2026-12-20: "The tree patches are too thick").

    uv run --with numpy python tools/showcase/thin_trees.py [--radius 2.0] [--seed 20261220] [--preview PNG]

Reads `data/examples/showcase/layout.txt` and the Showcase island's stored tree grid
(`data/islands/12-256.ground`), then keeps ordinary trees by a seeded Poisson-disk pass:
trees are visited in a random order and one is kept only if no kept tree stands closer
than RADIUS cells (2.0: no two kept trees side by side or corner to corner). Giants are
all kept and count as neighbors. A removed `t` cell becomes `.`; a removed tree on wild
ground (`,`, which keeps the stored island's trees) becomes `.` too, so the build clears
it while the rest of the wild ground keeps its own trees and rocks. Running it twice
thins twice: run it once on the layout you want to thin.
"""

import argparse
import zlib
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
LAYOUT = ROOT / "data/examples/showcase/layout.txt"
GROUND = ROOT / "data/islands/12-256.ground"
N = 256


def stored_trees():
    raw = GROUND.read_bytes()
    plain = zlib.decompress(raw[4:])
    assert plain[:4] == b"GRD1"
    off = 4 + 8 + 4 + (N + 1) ** 2 * 4
    return np.frombuffer(plain, np.uint8, N * N, off).reshape(N, N)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--radius", type=float, default=2.0)
    ap.add_argument("--seed", type=int, default=20261220)
    ap.add_argument("--preview")
    args = ap.parse_args()

    rows = [list(line) for line in LAYOUT.read_text().split("\n") if line]
    cells = np.array(rows)
    assert cells.shape == (N, N)
    wild = cells == ","
    trees = np.where(wild, stored_trees(), np.where(cells == "t", 1, np.where(cells == "T", 2, 0)))

    kept = trees == 2
    zs, xs = np.nonzero(trees == 1)
    r2 = args.radius * args.radius
    reach = int(np.ceil(args.radius))
    for i in np.random.default_rng(args.seed).permutation(len(zs)):
        z, x = zs[i], xs[i]
        z0, z1, x0, x1 = max(0, z - reach), min(N, z + reach + 1), max(0, x - reach), min(N, x + reach + 1)
        nz, nx = np.nonzero(kept[z0:z1, x0:x1])
        if len(nz) and (((nz + z0 - z) ** 2 + (nx + x0 - x) ** 2) < r2).any():
            continue
        kept[z, x] = True

    removed = (trees == 1) & ~kept
    cells[removed] = "."
    LAYOUT.write_text("".join("".join(r) + "\n" for r in cells))
    print(f"ordinary trees {int((trees == 1).sum())}, kept {int((kept & (trees == 1)).sum())}, removed {int(removed.sum())}")

    if args.preview:
        from PIL import Image

        img = np.full((N, N, 3), (150, 200, 120), np.uint8)
        img[wild & ~removed] = (200, 200, 170)
        for sym, rgb in {"#": (230, 200, 150), "!": (230, 200, 150), "=": (80, 80, 80), "X": (80, 80, 80), "+": (160, 110, 60), "*": (160, 110, 60)}.items():
            img[cells == sym] = rgb
        img[kept] = (20, 90, 30)
        Image.fromarray(img).resize((768, 768), Image.NEAREST).save(args.preview)


if __name__ == "__main__":
    main()
