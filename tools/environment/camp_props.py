"""Fit the generated axe and campfire for the game (Matt, 2026-12-11: "Make an
axe and fire in fal"). Both go through rebake.py to a small mesh and a 512 px
picture and are drawn with shaders/rifle.gdshader.

    python tools/environment/camp_props.py STAGE axe campfire   (STAGE/NAME.glb from generate.py)
    godot --headless --import
    godot --headless --script tools/environment/pack.gd -- STAGE/axe.json STAGE/campfire.json

The axe: its handle along +Y from the end of the grip (the origin) up to the
head, the cutting edge toward +Z, as `Axe` holds it (`Axe.LENGTH` long).
The campfire: standing on its base at y = 0, the middle of the log tepee at
the origin, where `Campfire` puts the flame, `SPAN` meters across.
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
AXE_LENGTH = 0.8   # meters, end of the grip to the top of the head
SPAN = 1.7         # the campfire's widest extent across the ground, meters
BUDGET = {"axe": 900, "campfire": 1800}
PIXELS = 512


def load(stage, name):
    doc, pos, norm, uv, indices, images = read_mesh(stage / (name + ".glb"))
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    pos, norm, uv, tri, image = rebake(pos, norm, uv, indices, image, BUDGET[name], PIXELS)
    groups = cKDTree(pos).query_ball_point(pos, 1e-5)
    norm = np.array([norm[g].sum(0) for g in groups])
    norm /= np.maximum(np.linalg.norm(norm, axis=1, keepdims=True), 1e-9)
    return pos, norm, uv, tri, image


def turn(pos, norm, ex, ey, ez):
    """New coordinates along the old-space unit vectors ex, ey, ez (right-handed)."""
    m = np.array([ex, ey, ez])
    return pos @ m.T, norm @ m.T


def fit_axe(pos, norm):
    # The longest horizontal axis is the handle.
    along = np.array([1.0, 0, 0]) if np.ptp(pos[:, 0]) > np.ptp(pos[:, 2]) else np.array([0, 0, 1.0])
    s = pos @ along
    lo, hi = s.min(), s.max()
    span = hi - lo
    # The head is the end that stands tallest.
    near_lo = s < lo + 0.15 * span
    near_hi = s > hi - 0.15 * span
    if np.ptp(pos[near_lo, 1]) > np.ptp(pos[near_hi, 1]):
        along = -along
        s = -s
        lo, hi = s.min(), s.max()
    head = s > hi - 0.15 * span
    middle = (s > lo + 0.4 * span) & (s < lo + 0.7 * span)
    line_y = float(np.median(pos[middle, 1]))
    # The blade reaches further from the handle's line than the poll does.
    below = line_y - pos[head, 1].min()
    above = pos[head, 1].max() - line_y
    edge = np.array([0, -1.0, 0]) if below > above else np.array([0, 1.0, 0])
    side = np.cross(along, edge)
    pos, norm = turn(pos, norm, side, along, edge)
    pos *= AXE_LENGTH / np.ptp(pos[:, 1])
    middle = (pos[:, 1] > pos[:, 1].min() + 0.4 * AXE_LENGTH) & (pos[:, 1] < pos[:, 1].min() + 0.7 * AXE_LENGTH)
    pos -= np.array([np.median(pos[middle, 0]), pos[:, 1].min(), np.median(pos[middle, 2])])
    return pos, norm, f"{np.ptp(pos[:, 2]):.2f} m from poll to edge, {np.ptp(pos[:, 0]):.3f} m thick"


def fit_campfire(pos, norm):
    pos = pos * (SPAN / max(np.ptp(pos[:, 0]), np.ptp(pos[:, 2])))
    y0 = pos[:, 1].min()
    top = pos[:, 1] > y0 + 0.7 * np.ptp(pos[:, 1])
    pos -= np.array([pos[top, 0].mean(), y0, pos[top, 2].mean()])
    return pos, norm, f"{np.ptp(pos[:, 1]):.2f} m tall, {np.ptp(pos[:, 0]):.2f} x {np.ptp(pos[:, 2]):.2f} m"


def build(stage, name):
    pos, norm, uv, tri, image = load(stage, name)
    pos, norm, note = (fit_axe if name == "axe" else fit_campfire)(pos, norm)
    image.save(OUT / (name + ".jpg"), quality=93)
    out = {
        "vertices": np.column_stack((pos, norm, uv)).round(5).tolist(),
        "indices": tri.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": name,
        "tree": False,
        "shader": "rifle",
    }
    (stage / (name + ".json")).write_text(json.dumps(out, separators=(",", ":")))
    print(f"{name}: {len(tri.reshape(-1, 3))} triangles, {len(pos)} vertices, {note}")


if __name__ == "__main__":
    for n in sys.argv[2:]:
        build(Path(sys.argv[1]), n)
