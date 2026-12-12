"""Fit the generated "employees only" bollard for the game (Matt, 2026-12-12).
It goes through rebake.py to a small mesh and a 256 px picture and is drawn
with shaders/rifle.gdshader, two posts a path cell in one MultiMesh (Bollards).

    python tools/environment/bollard.py STAGE        (STAGE/bollard.glb from generate.py)
    godot --headless --import
    godot --headless --script tools/environment/pack.gd -- STAGE/bollard.json

Standing on its footing at y = 0, the middle of the post at the origin,
`HEIGHT` meters tall.
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from camp_props import OUT, load, BUDGET

HEIGHT = 0.95
BUDGET["bollard"] = 500


def build(stage):
    pos, norm, uv, tri, image = load(stage, "bollard")
    pos = pos * (HEIGHT / np.ptp(pos[:, 1]))
    y0 = pos[:, 1].min()
    top = pos[:, 1] > y0 + 0.5 * HEIGHT   # the post, not its square footing
    pos -= np.array([0.5 * (pos[top, 0].min() + pos[top, 0].max()), y0, 0.5 * (pos[top, 2].min() + pos[top, 2].max())])
    image = image.resize((256, 256))
    image.save(OUT / "bollard.jpg", quality=93)
    out = {
        "vertices": np.column_stack((pos, norm, uv)).round(5).tolist(),
        "indices": tri.reshape(-1, 3)[:, ::-1].ravel().tolist(),
        "texture": "bollard",
        "tree": False,
        "shader": "rifle",
    }
    (stage / "bollard.json").write_text(json.dumps(out, separators=(",", ":")))
    print(f"bollard: {len(tri.reshape(-1, 3))} triangles, {len(pos)} vertices, "
          f"{np.ptp(pos[:, 0]):.2f} x {np.ptp(pos[:, 2]):.2f} m footing, {HEIGHT} m tall")


if __name__ == "__main__":
    build(Path(sys.argv[1]))
