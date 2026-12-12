"""Fit the generated rifle for the game (Matt, 2026-12-11: the owner's rifle in
a nature reserve): about 1,200 triangles, a new 512 px picture, the barrel
along +Z with the muzzle forward, the scope up and the origin at the butt on
the line of the bore.

    python tools/environment/rifle.py STAGE [flip] [upend] [name=rifle_iron]   (STAGE/NAME.glb from generate.py)
    godot --headless --import
    godot --headless --script tools/environment/pack.gd -- STAGE/rifle.json

`flip` turns it end for end if the muzzle came out behind, `upend` turns it
over if the scope came out underneath. It prints where the bore and the scope
lie, which `Rifle.BORE` and `Rifle.SCOPE` in scripts/entities/rifle.gd use.
"""
import io
import json
import sys
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh
from rebake import rebake

LENGTH = 1.12     # meters, butt to muzzle
BUDGET = 1200
PIXELS = 512
OUT = Path("assets/environment")


def build(stage, flip, upend, name="rifle"):
    doc, pos, norm, uv, indices, images = read_mesh(stage / f"{name}.glb")
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    pos, norm, uv, tri, image = rebake(pos, norm, uv, indices, image, BUDGET, PIXELS)
    tree = cKDTree(pos)
    groups = tree.query_ball_point(pos, 1e-5)
    norm = np.array([norm[g].sum(0) for g in groups])
    norm /= np.maximum(np.linalg.norm(norm, axis=1, keepdims=True), 1e-9)
    # The longest axis becomes Z (Y stays up).
    if np.ptp(pos[:, 0]) > np.ptp(pos[:, 2]):
        pos = pos[:, [2, 1, 0]] * np.array([-1, 1, 1])
        norm = norm[:, [2, 1, 0]] * np.array([-1, 1, 1])
    z0, z1 = pos[:, 2].min(), pos[:, 2].max()
    span = z1 - z0
    # The butt is the deep end: muzzle to +Z.
    near_lo = pos[:, 2] < z0 + 0.15 * span
    near_hi = pos[:, 2] > z1 - 0.15 * span
    if (np.ptp(pos[near_lo, 1]) < np.ptp(pos[near_hi, 1])) != flip:
        pos = pos * np.array([-1, 1, -1])
        norm = norm * np.array([-1, 1, -1])
    if upend:
        pos = pos * np.array([-1, -1, 1])
        norm = norm * np.array([-1, -1, 1])
    pos *= LENGTH / np.ptp(pos[:, 2])
    z0 = pos[:, 2].min()
    muzzle = pos[:, 2] > pos[:, 2].max() - 0.2 * LENGTH
    bore_y = float(np.median(pos[muzzle, 1]))
    pos -= np.array([(pos[:, 0].min() + pos[:, 0].max()) / 2, bore_y, z0])
    mid = (pos[:, 2] > 0.3 * LENGTH) & (pos[:, 2] < 0.6 * LENGTH)
    scope_top = float(pos[mid, 1].max())
    image.save(OUT / f"{name}.jpg", quality=93)
    out = {
        "vertices": np.column_stack((pos, norm, uv)).round(5).tolist(),
        "indices": tri.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": name,
        "tree": False,
        "shader": "rifle",
    }
    (stage / f"{name}.json").write_text(json.dumps(out, separators=(",", ":")))
    print(f"{name}: {len(tri.reshape(-1, 3))} triangles, {len(pos)} vertices, {np.ptp(pos[:, 2]):.2f} m long, "
          f"{np.ptp(pos[:, 1]):.2f} m deep, {np.ptp(pos[:, 0]):.2f} m wide, top of the scope {scope_top:.3f} m over the bore, "
          f"lowest point {pos[:, 1].min():.3f} m")


if __name__ == "__main__":
    names = [a[5:] for a in sys.argv[2:] if a.startswith("name=")]
    build(Path(sys.argv[1]), "flip" in sys.argv[2:], "upend" in sys.argv[2:], names[0] if names else "rifle")
