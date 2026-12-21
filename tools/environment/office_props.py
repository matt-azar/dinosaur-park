"""Fit the generated furniture of the owner's office (Matt, 2026-12-11: "Give the
player an office in the headquarters", "make sure the office looks nice. Use fal").

    python tools/environment/generate.py STAGE ref NAME...    (FURNITURE wording)
    python tools/environment/generate.py STAGE mesh NAME...
    MESHOPT_LIBRARY=... python tools/environment/office_props.py STAGE NAME...

Each piece goes through rebake.py to a small mesh with a picture of its own and is
drawn with the usual environment shader (ParkArt.mesh). It stands on its base at
y = 0, centered over the origin, its front (the side a visitor sees) toward +Z,
scaled so the measure in SIZE comes out right (the other two follow).
Interior._room_hq places them.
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

OUT = Path("assets/environment")
# name: (axis, meters, triangles, picture size, quarter turns about +Y to face +Z)
SIZE = {
    "owner_desk": ("x", 2.0, 3000, 1024, 1),
    "owner_chair": ("y", 1.25, 2400, 512, 0),
    "trophy_cabinet": ("y", 2.2, 4000, 1024, 0),
    "office_computer": ("x", 0.55, 2400, 512, 0),
    "chesterfield_sofa": ("x", 2.1, 2600, 1024, 0),
    "office_bookcase": ("y", 2.2, 4000, 1024, 0),
    "fossil_skull": ("x", 0.95, 3200, 1024, 0),
    "floor_globe": ("y", 1.0, 2000, 512, 0),
    "banker_lamp": ("y", 0.42, 1200, 256, 0),
    "reception_desk": ("x", 2.2, 3000, 1024, 0),
    "filing_cabinet": ("y", 1.3, 1500, 512, 0),
    "visitor_chair": ("y", 1.0, 1800, 512, 0),
    "potted_palm": ("y", 1.8, 3000, 512, 0),
    "framed_painting": ("x", 1.6, 1500, 1024, 0),
    "island_map": ("x", 1.4, 1200, 1024, 0),
    "coffee_table": ("x", 1.2, 2000, 512, 0),
    "camp_locker": ("x", 1.1, 1800, 512, 0),
    "camp_cot": ("x", 1.9, 2000, 512, 0),
    "camp_gate": ("x", 1.7, 1600, 512, 0),
    "camp_spear": ("x", 2.0, 500, 256, 0),
    "camp_snare": ("y", 1.0, 900, 256, 0),
    "supply_crate": ("x", 1.0, 1500, 512, 0),
    # Dinosaur nest and egg (2026-12-20): unit sizes, the game scales them to the species.
    "dino_nest": ("x", 1.0, 1800, 512, 0),
    "dino_egg": ("y", 1.0, 500, 256, 0),
    # Sliding fence gate leaves (Gates, 2026-12-13): fitted by width, the game sets the height.
    "gate_slide": ("x", 1.9, 1200, 512, 0),
    "gate_slide_high": ("x", 1.9, 1600, 512, 0),
}
AXES = {"x": 0, "y": 1, "z": 2}


def load(stage, name, budget, pixels):
    doc, pos, norm, uv, indices, images = read_mesh(stage / (name + ".glb"))
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    pos, norm, uv, tri, image = rebake(pos, norm, uv, indices, image, budget, pixels)
    groups = cKDTree(pos).query_ball_point(pos, 1e-5)
    merged = np.array([norm[g].sum(0) for g in groups])
    length = np.linalg.norm(merged, axis=1, keepdims=True)
    # Opposite faces sharing a point (a twig, a thin shell) cancel: keep the
    # vertex's own normal there, as the game refuses a model with a zero one.
    own = norm / np.maximum(np.linalg.norm(norm, axis=1, keepdims=True), 1e-9)
    own[np.linalg.norm(own, axis=1) < 0.5] = (0, 1, 0)
    norm = np.where(length > 1e-4, merged / np.maximum(length, 1e-9), own)
    return pos, norm, uv, tri, image


def build(stage, name):
    axis, meters, budget, pixels, turns = SIZE[name]
    pos, norm, uv, tri, image = load(stage, name, budget, pixels)
    for _ in range(turns % 4):
        # A quarter turn about +Y: (x, z) -> (z, -x).
        pos = np.column_stack((pos[:, 2], pos[:, 1], -pos[:, 0]))
        norm = np.column_stack((norm[:, 2], norm[:, 1], -norm[:, 0]))
    pos = pos * (meters / np.ptp(pos[:, AXES[axis]]))
    lo, hi = pos.min(0), pos.max(0)
    pos -= np.array([(lo[0] + hi[0]) * 0.5, lo[1], (lo[2] + hi[2]) * 0.5])
    image.save(OUT / (name + ".jpg"), quality=92)
    out = {
        "vertices": np.column_stack((pos, norm, uv)).round(5).tolist(),
        "indices": tri.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": name,
        "tree": False,
        "budget": {"near": budget, "pixels": pixels},
    }
    (stage / (name + ".json")).write_text(json.dumps(out, separators=(",", ":")))
    ext = np.ptp(pos, 0)
    print(f"{name}: {len(tri.reshape(-1, 3))} triangles, {ext[0]:.2f} x {ext[1]:.2f} x {ext[2]:.2f} m")


if __name__ == "__main__":
    for n in sys.argv[2:]:
        build(Path(sys.argv[1]), n)
