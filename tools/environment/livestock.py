"""Fit a generated goat or pig for the game: a mesh with smooth outlines, its
own picture, and the weights the livestock shader swings its legs and lowers
its head by.

    python tools/environment/livestock.py STAGE NAME [TURNS]   (STAGE/NAME.glb from generate.py; TURNS quarter turns to face +Z, if not the usual ones)

The source stands square, facing +Z. UV2.x is how far down a leg a vertex is
(0 at the belly line, 1 at the foot), negative for the front-left and
hind-right legs, which swing together; UV2.y is how much of the head and neck
it is. The belly line, the shoulder the neck turns about and the lengths are
in SPECS. The tool prints the three numbers `livestock` in
src/presentation/models.zig gives the shader. Distant animals draw the levels
tools/standalone/art/scenery_lods.py makes from the result.
"""
import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "rigging"))
from rig import read_mesh
from rebake import rebake

# Length nose to tail (m), triangles, picture size, belly line and shoulder
# height as shares of the height, how far in front of the forelegs the neck starts
# (share of the length).
SPECS = {
    "goat": (1.15, 6000, 1024, 0.40, 0.68, -0.08),
    "pig": (1.35, 6000, 1024, 0.44, 0.66, 0.02),
}
TURNS = {"pig": 1}
GAMMA = {"pig": 0.8}
OUT = Path(__file__).resolve().parents[2] / "assets/standalone/environment"


def write_glb(path, name, columns, tri, extras):
    """The mesh beside its picture, laid out like the other environment models."""
    binary, views, accessors = bytearray(), [], []
    for data, shape in [*columns, (tri.ravel(), "SCALAR")]:
        order = shape == "SCALAR"
        a = np.ascontiguousarray(data, "<u4" if order else "<f4")
        views.append(dict(buffer=0, byteOffset=len(binary), byteLength=a.nbytes, target=34963 if order else 34962))
        accessors.append(dict(bufferView=len(views) - 1, componentType=5125 if order else 5126, count=len(a), type=shape))
        if len(accessors) == 1:
            accessors[0].update(min=a.min(0).tolist(), max=a.max(0).tolist())
        binary.extend(a.tobytes())
    material = dict(doubleSided=True, extras=extras, pbrMetallicRoughness=dict(
        baseColorTexture=dict(index=0), metallicFactor=0.0, roughnessFactor=0.9))
    attributes = dict(POSITION=0, NORMAL=1, TEXCOORD_0=2, TEXCOORD_1=3)
    doc = dict(asset=dict(version="2.0", generator="Dinosaur Park"), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0)],
               meshes=[dict(name=name, primitives=[dict(attributes=attributes, indices=4, material=0, mode=4)])],
               materials=[material], textures=[dict(sampler=0, source=0)], samplers=[dict(wrapS=33071, wrapT=33071)],
               images=[dict(uri=name + ".png")], buffers=[dict(byteLength=len(binary))], bufferViews=views, accessors=accessors)
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(binary), len(text), b"JSON")
                     + text + struct.pack("<I4s", len(binary), b"BIN\0") + binary)


def build(stage, name, turns=None):
    length, budget, pixels, belly, shoulder, neck = SPECS[name]
    doc, pos, norm, uv, indices, images = read_mesh(stage / (name + ".glb"))
    # A source that does not face +Z is turned in quarter turns about the upright.
    for _ in range((TURNS.get(name, 0) if turns is None else turns) % 4):
        pos = np.column_stack((pos[:, 2], pos[:, 1], -pos[:, 0]))
        norm = np.column_stack((norm[:, 2], norm[:, 1], -norm[:, 0]))
    prim = doc["meshes"][0]["primitives"][0]
    material = doc["materials"][prim.get("material", 0)]
    texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
    image = Image.open(io.BytesIO(images[doc["textures"][texture]["source"]])).convert("RGB")
    # The pig's own layout is thousands of scraps, so the picture is painted anew.
    pos, norm, uv, tri, image = rebake(pos, norm, uv, indices, image, budget, pixels)
    tri = tri.reshape(-1, 3)
    # One smooth normal per place: an animal has no hard edges.
    tree = cKDTree(pos)
    groups = tree.query_ball_point(pos, 1e-5)
    smooth = np.array([norm[g].sum(0) for g in groups])
    # Where the two faces of a thin ear or a sliver cancel out, a point keeps its
    # own direction. The game refuses a model with a normal of no length.
    size = np.linalg.norm(smooth, axis=1, keepdims=True)
    norm = np.where(size > 1e-3, smooth, norm)
    size = np.linalg.norm(norm, axis=1, keepdims=True)
    norm = np.where(size > 1e-3, norm / np.maximum(size, 1e-9), (0.0, 1.0, 0.0))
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
    # The belly between the legs and a tail behind them hang still.
    side = np.clip((np.abs(pos[:, 0]) - 0.01) / 0.03, 0, 1)
    leg *= side * side * (3 - 2 * side) * (pos[:, 2] > -front - 0.06 * length)
    pair = np.where((pos[:, 0] > 0) == (pos[:, 2] > 0), 1.0, -1.0)
    start = front + neck * length
    head = np.clip((pos[:, 2] - start) / (0.12 * length), 0, 1)
    head = head * head * (3 - 2 * head) * np.clip((pos[:, 1] - hip) / (0.25 * hip), 0, 1)
    # The bake comes out pale beside the park's other models (not the wild pig's
    # dark hide, which is lifted a little so it does not read as a black shape).
    rgb = (np.asarray(image, np.float32) / 255) ** GAMMA.get(name, 1.2)
    image = Image.fromarray((rgb * 255).astype(np.uint8))
    image.save(OUT / (name + ".png"))
    look = [round(float(v), 4) for v in (hip, shoulder * height, start)]
    write_glb(OUT / (name + ".glb"), name, [(pos, "VEC3"), (norm, "VEC3"), (uv, "VEC2"), (np.column_stack((leg * pair, head)), "VEC2")],
              tri, dict(hip=look[0], shoulder=look[1:]))
    print(f"{name}: {len(tri)} triangles, {len(pos)} vertices, {height:.2f} m tall, belly line {hip:.2f} m, feet {front:.2f} m ahead, shader {look}")


if __name__ == "__main__":
    build(Path(sys.argv[1]), sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else None)
