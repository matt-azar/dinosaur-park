"""Fit a generated goat or pig for the game: a few hundred triangles, a new
picture, and the weights `shaders/livestock.gdshader` swings its legs and
lowers its head by.

    python tools/environment/livestock.py STAGE NAME [TURNS]   (STAGE/NAME.glb from generate.py; TURNS quarter turns if it does not face +Z)
    godot --headless --import
    godot --headless --script tools/environment/pack.gd -- STAGE/NAME.json

The source stands square, facing +Z. UV2.x is how far down a leg a vertex is
(0 at the belly line, 1 at the foot), negative for the front-left and
hind-right legs, which swing together; UV2.y is how much of the head and neck
it is. The belly line, the shoulder the neck turns about and the lengths are
in SPECS and are written into the mesh for the game to read.
"""
import json
import sys
from pathlib import Path

import numpy as np
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh
from rebake import rebake

import io
from PIL import Image

# Length nose to tail (m), triangles, picture size, belly line and shoulder
# height as shares of the height, how far in front of the forelegs the neck starts
# (share of the length).
SPECS = {
    "goat": (1.15, 700, 512, 0.40, 0.68, -0.08),
    "pig": (1.35, 700, 512, 0.44, 0.66, 0.02),
}
GAMMA = {"pig": 0.8}
OUT = Path("assets/environment")


def build(stage, name, turns=0):
    length, budget, pixels, belly, shoulder, neck = SPECS[name]
    doc, pos, norm, uv, indices, images = read_mesh(stage / (name + ".glb"))
    # A source that does not face +Z is turned in quarter turns about the upright.
    for _ in range(turns % 4):
        pos = np.column_stack((pos[:, 2], pos[:, 1], -pos[:, 0]))
        norm = np.column_stack((norm[:, 2], norm[:, 1], -norm[:, 0]))
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    pos, norm, uv, tri, image = rebake(pos, norm, uv, indices, image, budget, pixels)
    # One smooth normal per place: an animal has no hard edges.
    tree = cKDTree(pos)
    groups = tree.query_ball_point(pos, 1e-5)
    norm = np.array([norm[g].sum(0) for g in groups])
    norm /= np.maximum(np.linalg.norm(norm, axis=1, keepdims=True), 1e-9)
    pos = pos - np.array([(pos[:, 0].min() + pos[:, 0].max()) / 2, pos[:, 1].min(), 0])
    low = pos[pos[:, 1] < 0.15 * pos[:, 1].max()]
    mid = (low[:, 2].min() + low[:, 2].max()) / 2
    # The middle of the four feet is the animal's own middle.
    pos[:, 2] -= mid
    front = low[low[:, 2] > mid][:, 2].max() - mid
    scale = length / np.ptp(pos[:, 2])
    pos *= scale
    front *= scale
    height = pos[:, 1].max()
    hip = belly * height
    leg = np.clip((hip - pos[:, 1]) / hip, 0, 1) ** 0.8
    pair = np.where((pos[:, 0] > 0) == (pos[:, 2] > 0), 1.0, -1.0)
    start = front + neck * length
    head = np.clip((pos[:, 2] - start) / (0.12 * length), 0, 1)
    head = head * head * (3 - 2 * head) * np.clip((pos[:, 1] - hip) / (0.25 * hip), 0, 1)
    # The bake comes out pale beside the park's other models (not the wild pig's
    # dark hide, which is lifted a little so it does not read as a black shape).
    rgb = (np.asarray(image, np.float32) / 255) ** GAMMA.get(name, 1.2)
    image = Image.fromarray((rgb * 255).astype(np.uint8))
    image.save(OUT / (name + ".jpg"), quality=93)
    rows = np.column_stack((pos, norm, uv))
    out = {
        "vertices": rows.round(5).tolist(),
        "uv2": np.column_stack((leg * pair, head)).round(4).tolist(),
        "indices": tri.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": name,
        "tree": False,
        "shader": "livestock",
        "meta": {"hip": round(float(hip), 4), "shoulder": [round(float(shoulder * height), 4), round(float(start), 4)],
                 "height": round(float(height), 4), "length": length},
    }
    (stage / (name + ".json")).write_text(json.dumps(out, separators=(",", ":")))
    print(f"{name}: {len(tri)} triangles, {len(pos)} vertices, {height:.2f} m tall, belly line {hip:.2f} m, feet {front:.2f} m ahead")


if __name__ == "__main__":
    build(Path(sys.argv[1]), sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 0)
