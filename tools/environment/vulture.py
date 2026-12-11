"""Fit the generated vulture for the game: a few hundred triangles, a new
picture, and in UV2.x how far out along a wing each vertex is, which
`shaders/vulture.gdshader` flaps it by.

    python tools/environment/vulture.py STAGE    (STAGE/vulture.glb from generate.py)
    godot --headless --import
    godot --headless --script tools/environment/pack.gd -- STAGE/vulture.json

The bird glides with its wings out flat. It is turned so the wings lie along
X and the head points to +Z, and centered on its body.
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

SPAN = 2.4        # meters, wing tip to wing tip
BUDGET = 900
PIXELS = 512
OUT = Path("assets/environment")


def build(stage, flip):
    doc, pos, norm, uv, indices, images = read_mesh(stage / "vulture.glb")
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    pos, norm, uv, tri, image = rebake(pos, norm, uv, indices, image, BUDGET, PIXELS)
    tree = cKDTree(pos)
    groups = tree.query_ball_point(pos, 1e-5)
    norm = np.array([norm[g].sum(0) for g in groups])
    norm /= np.maximum(np.linalg.norm(norm, axis=1, keepdims=True), 1e-9)
    # Wings along X: if the bird came out the other way round, a quarter turn about Y.
    if np.ptp(pos[:, 2]) > np.ptp(pos[:, 0]):
        pos = pos[:, [2, 1, 0]] * np.array([-1, 1, 1])
        norm = norm[:, [2, 1, 0]] * np.array([-1, 1, 1])
    if flip:
        pos = pos * np.array([-1, 1, -1])
        norm = norm * np.array([-1, 1, -1])
    half = np.abs(pos[:, 0]).max()
    body = np.abs(pos[:, 0]) < 0.12 * half
    pos -= np.array([(pos[:, 0].min() + pos[:, 0].max()) / 2, pos[body, 1].mean(), (pos[body, 2].min() + pos[body, 2].max()) / 2])
    pos *= SPAN / np.ptp(pos[:, 0])
    out_along = np.clip((np.abs(pos[:, 0]) - 0.14 * SPAN / 2) / (0.86 * SPAN / 2), 0, 1)
    image.save(OUT / "vulture.jpg", quality=93)
    out = {
        "vertices": np.column_stack((pos, norm, uv)).round(5).tolist(),
        "uv2": np.column_stack((out_along, np.zeros(len(pos)))).round(4).tolist(),
        "indices": tri.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": "vulture",
        "tree": False,
        "shader": "vulture",
    }
    (stage / "vulture.json").write_text(json.dumps(out, separators=(",", ":")))
    print(f"vulture: {len(tri) // 3 if tri.ndim == 1 else len(tri)} triangles, {len(pos)} vertices, {np.ptp(pos[:, 2]):.2f} m long, {np.ptp(pos[:, 1]):.2f} m deep")


if __name__ == "__main__":
    build(Path(sys.argv[1]), "flip" in sys.argv[2:])
