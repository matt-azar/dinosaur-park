"""Builds small textured props in Blender to replace code-built stand-ins.

Each prop is modeled at high detail (smooth, displaced shapes with procedural
paint), reduced to a game mesh within its triangle budget, unwrapped, and
baked: color (with a little occlusion) and a tangent-space normal map from
the detailed model. The result is written as NAME.glb with NAME.png and
NAME_n.png beside it, in game coordinates (meters, Y up, +Z forward).

    uv run --python 3.13 --with bpy==5.3.0 --with numpy --with pillow python tools/blender/props/props.py [names...] [--out DIR] [--preview DIR]

With no names every prop is built. --preview renders a picture of each game
mesh with its baked maps. See docs/handoffs/standins-audit.md.
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy  # noqa: E402

import glb  # noqa: E402
import kit  # noqa: E402
import shapes  # noqa: E402
import shapes_gear  # noqa: E402,F401
import shapes_fauna  # noqa: E402,F401
import shapes_tunnel_decor  # noqa: E402,F401
import shapes_tunnel  # noqa: E402,F401

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))


def main():
    args = sys.argv[1:]
    out = os.path.join(ROOT, "assets", "standalone", "camp")
    preview = None
    names = []
    i = 0
    while i < len(args):
        if args[i] == "--out":
            out = args[i + 1]
            i += 2
        elif args[i] == "--preview":
            preview = args[i + 1]
            i += 2
        else:
            names.append(args[i])
            i += 1
    todo = names or list(shapes.PROPS)
    # A merged part changes a model it does not own: build it only by name.
    if not names:
        todo = [n for n in todo if "into" not in shapes.PROPS[n]]
    for name in todo:
        spec = shapes.PROPS[name]
        random.seed(name)
        kit.reset()
        hi = spec["build"]()
        if "game" in spec:
            lo = kit.finish(kit.join(spec["game"]()), spec["tris"], spec.get("sharp", 40))
        else:
            lo = kit.game_mesh(hi, spec["tris"], spec.get("sharp", 40))
        color, normal = kit.bake(lo, hi, spec["size"], ground=spec.get("ground", True), ao=spec.get("ao", 0.55), ray=spec.get("ray", 0.02))
        tris = glb.write(lo, color, normal, out, name, double=spec.get("double", False), roughness=spec.get("roughness", 0.86))
        print(f"{name}: {tris} triangles")
        if "into" in spec:
            # A part of another model (the rifle's sights): its own GLB is
            # only the step that merges it into the target.
            glb.merge(os.path.join(out, spec["into"] + ".glb"), os.path.join(out, name + ".glb"), name)
            os.remove(os.path.join(out, name + ".glb"))
        if preview:
            kit.preview(lo, os.path.join(out, name + ".png"), os.path.join(out, name + "_n.png"), os.path.join(preview, name + ".png"), spec.get("view", (1.0, 30)))


if __name__ == "__main__":
    main()
