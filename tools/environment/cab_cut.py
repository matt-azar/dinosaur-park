"""Cut the baked-in steering wheels and dash blocks out of vehicle bodies.

Matt (2026-12-21): the security cart, medic buggy, ranger jeep and tour
truck get the Blender cab of the utility trucks (cab_dash, cab_wheel and the
gauge needle, placed by src/presentation/cockpit.zig) instead of the static
wheel and dash the generator (or the 0.3.1 safari builder) baked into their
shells. Every triangle lying wholly inside one of a vehicle's boxes (x, y, z
ranges in the fitted model, front +Z, up +Y, the driver on +X) is dropped,
so the outer skin, which reaches outside the boxes, stays whole.

    uv run --with numpy python tools/environment/cab_cut.py [NAME ...] [--out DIR]

The GLBs in assets/standalone/environment are edited in place: run it on the
uncut models only (restore them from git history to change a box). See
docs/handoffs/standins-audit.md.
"""

import sys
from pathlib import Path

import numpy as np

import glass_cut

ENV = glass_cut.ENV

CUTS = {
    "security_cart": [((-0.75, 0.7, -0.1), (0.75, 1.5, 0.9))],
    "medic_buggy": [((-0.75, 0.7, -0.1), (0.75, 1.5, 0.9))],
    "ranger": [((-1.0, 0.9, -0.2), (1.0, 1.7, 0.9))],
    "tour": [((-0.85, 1.3, 0.5), (0.85, 1.8, 1.3))],
}


def cut(name, out):
    doc, accessor = glass_cut.read(ENV / f"{name}.glb")
    primitives = []
    dropped = 0
    for p in doc["meshes"][0]["primitives"]:
        attributes = {k: accessor(v) for k, v in p["attributes"].items()}
        triangles = accessor(p["indices"]).reshape(-1, 3)
        corners = attributes["POSITION"][triangles]
        keep = np.ones(len(triangles), bool)
        for lo, hi in CUTS[name]:
            keep &= ~np.all((corners >= lo) & (corners <= hi), axis=(1, 2))
        dropped += int((~keep).sum())
        primitives.append((p.get("material"), attributes, triangles[keep].reshape(-1)))
    glass_cut.write(out / f"{name}.glb", doc, primitives)
    print(f"{name}: {dropped} triangles dropped")


def main():
    args = sys.argv[1:]
    out = ENV
    if "--out" in args:
        i = args.index("--out")
        out = Path(args[i + 1])
        del args[i : i + 2]
    for name in args or CUTS:
        cut(name, out)


if __name__ == "__main__":
    main()
