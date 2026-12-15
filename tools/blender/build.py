"""Builds experimental creature GLBs and textures in export/procedural-models/.
For production rigs use tools/rigging/rig.py and docs/models.md.

Needs Blender's Python module (pip install bpy==5.3.0, Python 3.13):

    python tools/blender/build.py [names...] [--tex=1024] [--keep=file.blend] [--cache=DIR]
    python tools/blender/build.py [names...] --repaint=DIR

With no names every model is built. --keep saves the Blender scene for
inspection. --cache saves the baked maps; --repaint paints the albedo again
from them in a few seconds (for tuning colors without rebuilding).
"""

import os
import resource
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy  # noqa: E402
import numpy as np  # noqa: E402

import dinos  # noqa: E402
import lib  # noqa: E402

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
# The procedural models are retained for offline experiments.
# Production assets come from tools/rigging/rig.py.
OUT = os.path.join(ROOT, "export", "procedural-models")
os.makedirs(OUT, exist_ok=True)


def build(name, spec, tex=None, keep=None, cache=None):
    t0 = time.time()
    lib.reset()
    m = spec.model
    tex = tex or spec.tex
    mats = lib.make_materials()
    details = [
        (lib.noise_texture("lumps", 'CLOUDS', 0.35, noise_depth=2), spec.details[0]),
        (lib.noise_texture("scutes", 'VORONOI', 0.07), spec.details[1]),
    ]
    print(name, ": sculpting")
    body_hi, body_s = lib.sculpt(m, "body", spec.voxel, details=details)
    jaw_hi, jaw_s = lib.sculpt(m, "jaw", spec.voxel * 0.8, details=details[:1])
    rigid = [(g, bone, faces, mat) + lib.sculpt(m, g, spec.voxel, details=details) for g, bone, faces, mat in spec.rigid]
    print(name, ": retopology (%.1fs)" % (time.time() - t0))
    body_lo = lib.retopo(body_s, spec.faces, name + "_body")
    jaw_lo = lib.retopo(jaw_s, spec.jaw_faces, name + "_jaw")
    lib.use_materials(body_lo, mats, lib.M_HIDE)
    lib.use_materials(jaw_lo, mats, lib.M_JAW)
    # The sculpts carry the materials too: the cavity bake reads them.
    lib.use_materials(body_hi, mats, lib.M_HIDE)
    lib.use_materials(jaw_hi, mats, lib.M_JAW)
    for _g, _b, _f, mat, hi, _sm in rigid:
        lib.use_materials(hi, mats, mat)
    rigid_lo = []
    for g, bone, faces, mat, hi, sm in rigid:
        lo_g = lib.retopo(sm, faces, name + "_" + g)
        lib.use_materials(lo_g, mats, mat)
        rigid_lo.append((lo_g, bone))
    hard = lib.hard_object(m, mats)
    # A copy of the hard parts joins the sculpt so bakes onto them find themselves.
    hard_hi = hard.copy()
    hard_hi.data = hard.data.copy()
    bpy.context.scene.collection.objects.link(hard_hi)
    print(name, ": rigging (%.1fs)" % (time.time() - t0))
    arm = lib.armature(name + "_rig", spec.bones)
    lib.skin([body_lo], arm, no_auto={"jaw"})
    lib.assign_group(jaw_lo, "jaw")
    for lo_g, bone in rigid_lo:
        lib.assign_group(lo_g, bone)
    lo = lib.join([body_lo, jaw_lo] + [o for o, _b in rigid_lo] + [hard], name)
    lib.unwrap(lo)
    print(name, ": baking %dpx (%.1fs)" % (tex, time.time() - t0))
    maps = lib.bake_maps(lo, [body_hi, jaw_hi, hard_hi] + [r[4] for r in rigid], tex, mats, ray=spec.ray)
    if cache:
        os.makedirs(cache, exist_ok=True)
        np.savez_compressed(os.path.join(cache, name + ".npz"), **maps)
    paint_maps(name, spec, maps)
    for o in [body_hi, jaw_hi, hard_hi, body_s, jaw_s] + [r[4] for r in rigid] + [r[5] for r in rigid]:
        o.hide_set(True)
    if keep:
        bpy.ops.wm.save_as_mainfile(filepath=keep)
    lib.export(lo, arm, os.path.join(OUT, name + ".glb"))
    tris = sum(len(p.vertices) - 2 for p in lo.data.polygons)
    peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 1024.0
    print(name, ": done, %d triangles, %d vertices, %.1fs, peak memory %.0f MB" % (tris, len(lo.data.vertices), time.time() - t0, peak))


def paint_maps(name, spec, maps):
    """Paints the albedo from the baked maps and writes both textures."""
    rgb, kind = spec.paint(maps)
    ao = maps["ao"]
    # Eyes sit in sockets that the AO darkens to black; keep them bright.
    eye = (maps["id"] == lib.M_EYE) | (maps["id"] == lib.M_PUPIL)
    ao = np.where(eye, np.maximum(ao, 0.85), ao)
    rgb = rgb * (0.5 + 0.5 * ao)[..., None]
    os.makedirs(OUT, exist_ok=True)
    # Keep the bake margin (8 px), fill the rest.
    mask = lib.grow(maps["mask"], 8)
    albedo = lib.fill(np.concatenate([np.clip(rgb, 0, 1), kind[..., None]], -1), mask)
    lib.save_png(os.path.join(OUT, name + "_albedo.png"), albedo)
    lib.save_png(os.path.join(OUT, name + "_normal.png"), lib.fill(maps["tnormal"], mask))


def main():
    args = sys.argv[1:]
    names = [a for a in args if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in args if a.startswith("--") and "=" in a)
    for name in names or list(dinos.SPECS):
        if "repaint" in opts:
            # Paint again from the maps a --cache=DIR build saved (no Blender work).
            data = np.load(os.path.join(opts["repaint"], name + ".npz"))
            paint_maps(name, dinos.SPECS[name](), {k: data[k] for k in data.files})
            print(name, ": repainted")
            continue
        build(name, dinos.SPECS[name](), int(opts["tex"]) if "tex" in opts else None, opts.get("keep"), opts.get("cache"))


main()
