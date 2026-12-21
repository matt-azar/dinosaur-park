"""Compare island.gd and island.zig binary surveys with a common ruler.

Run with uv run --with numpy tools/comparison/island.py DIRECTORY.
Each height file is a square grid of little-endian float32 corners followed by
one byte per tile (water, sea, tree, giant, rock in bits 0..4). The last line
of its companion log includes the landing and measured height-query drift.
"""

import argparse
import csv
import re
import sys
from collections import deque
from pathlib import Path

import numpy as np


def connected(field):
    """Independent four-way sea fill from the wet outside boundary."""
    wet = field.tolist()
    n = len(wet)
    if not (field[0].all() and field[-1].all() and field[:, 0].all() and field[:, -1].all()):
        raise ValueError("dry cell on the edge")
    wet[0][0] = False
    queue = deque([(0, 0)])
    while queue:
        x, z = queue.popleft()
        for i, j in ((x-1, z), (x+1, z), (x, z-1), (x, z+1)):
            if 0 <= i < n and 0 <= j < n and wet[j][i]:
                wet[j][i] = False
                queue.append((i, j))
    return field & ~np.asarray(wet)


def measure(path, n):
    raw = path.read_bytes()
    meta = re.search(r"landing=\((\d+), (\d+)\).*?drift=([\d.eE+-]+)",
                     path.with_suffix(".log").read_text())
    if not meta or float(meta[3]) >= .001:
        raise ValueError(f"{path} lacks a matching corner test")
    x, z = int(meta[1]), int(meta[2])
    boundary = 4*(n+1)**2
    h = np.frombuffer(raw[:boundary], "<f4").reshape(n+1, n+1)
    if not np.isfinite(h).all():
        raise ValueError("nonfinite height")
    tags = np.frombuffer(raw[boundary:], "u1").reshape(n, n)
    wet, sea, tree, giants, rock = (tags & bit != 0 for bit in (1, 2, 4, 8, 16))
    if not np.array_equal(connected(wet), sea):
        raise ValueError(f"{path} sea differs from edge flood")
    if np.any(giants & ~tree):
        raise ValueError("giant without tree")
    # The 0.3.1 generator wrote giant tags directly without refreshing
    # its giant_near lookup for each insertion. Count close pairs on both.
    pairs = sum(int(giants[max(0,j-2):j+3, max(0,i-2):i+3].sum()) - 1
                for j, i in np.argwhere(giants)) // 2
    windows = np.lib.stride_tricks.sliding_window_view
    cell = windows(h, (2, 2))
    slope = np.ptp(cell, axis=(-1, -2))
    center = cell.mean(axis=(-1, -2))
    clearings = windows(~(tree | wet | rock), (5, 5)).all(axis=(-1, -2))
    stand = windows(np.pad(tree, 2), (5, 5)).sum(axis=(-1, -2))
    levels = center[~wet]
    if wet[z, x]:
        raise ValueError("landing is under water")
    return dict(
        landing=z, dry=int((~wet).sum()), fresh=int((wet & ~sea).sum()), ocean=int(sea.sum()),
        peak=round(float(h.max()), 2), p10=round(float(np.percentile(levels, 10)), 2),
        p90=round(float(np.percentile(levels, 90)), 2),
        gentle=int((~wet & (slope <= .6)).sum()), cliffs=int((~wet & (slope > 2.5)).sum()),
        trees=int(tree.sum()), giants=int(giants.sum()), close_pairs=pairs, rocks=int(rock.sum()),
        nearby=round(float(stand[tree].mean()) - 1, 2) if tree.any() else 0,
        clear=int(clearings.sum()),
    )


def main(directory):
    writer = None
    for n in (128, 192, 256, 384):
        for seed in (7, 1234, 1235):
            for edition in ("old", "new"):
                path = directory / f"{edition}-{n}-{seed}.bin"
                row = dict(edition=edition, cells=n, seed=seed, **measure(path, n))
                if writer is None:
                    writer = csv.DictWriter(sys.stdout, row, lineterminator="\n")
                    writer.writeheader()
                writer.writerow(row)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    main(parser.parse_args().directory)
