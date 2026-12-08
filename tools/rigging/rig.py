"""Bind the approved single-mesh GLBs to the park's runtime animation skeleton.

Run with Python 3, numpy, scipy and Pillow. Input is the directory containing
the eight named source GLBs. Output is the game's assets/models directory.
"""

import argparse
import io
import json
import math
import struct
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial.transform import Rotation

FILES = {
    "hadrosaur": "Edmontosaurus",
    "tyrannosaur": "T-rex",
    "ceratopsian": "Triceratops",
    "stegosaur": "Stegosaurus",
    "raptor": "Deinonychus",
    "sauropod": "Brachiosaurus",
    "theropod": "Allosaurus",
    "spinosaur": "Spinosaurus",
}


def read_mesh(path):
    raw = path.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + size])
    binary = raw[28 + size :]

    def view(index):
        v = doc["bufferViews"][index]
        start = v.get("byteOffset", 0)
        return binary[start : start + v["byteLength"]]

    def array(index):
        a = doc["accessors"][index]
        dtype = {5126: "<f4", 5125: "<u4", 5123: "<u2"}[a["componentType"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        stride = doc["bufferViews"][a["bufferView"]].get("byteStride", np.dtype(dtype).itemsize * width)
        return np.ndarray(
            (a["count"], width),
            dtype,
            view(a["bufferView"]),
            a.get("byteOffset", 0),
            strides=(stride, np.dtype(dtype).itemsize),
        ).copy()

    assert len(doc["meshes"]) == len(doc["meshes"][0]["primitives"]) == 1
    prim = doc["meshes"][0]["primitives"][0]
    attr = prim["attributes"]
    world = np.eye(4)
    (i,) = doc["scenes"][doc.get("scene", 0)]["nodes"]
    while True:
        node = doc["nodes"][i]
        local = np.eye(4)
        local[:3, :3] = Rotation.from_quat(node.get("rotation", [0, 0, 0, 1])).as_matrix() @ np.diag(
            node.get("scale", [1] * 3)
        )
        local[:3, 3] = node.get("translation", [0] * 3)
        world = world @ local
        if "mesh" in node:
            break
        (i,) = node["children"]
    verts = array(attr["POSITION"]) @ world[:3, :3].T + world[:3, 3]
    normals = array(attr["NORMAL"]) @ np.linalg.inv(world[:3, :3])
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-12)
    images = [view(img["bufferView"]) for img in doc["images"]]
    return doc, verts, normals, array(attr["TEXCOORD_0"]), array(prim["indices"]), images


# Landmarks measured on each source silhouette. Each pair is (fraction of
# nose-to-tail length from the tail tip, fraction of total height above ground).
# Tail root, pelvis, shoulder, mid-neck, skull base, jaw hinge, snout.
SPINES = {
    "hadrosaur": [
        (0.43, 0.67),
        (0.59, 0.72),
        (0.77, 0.61),
        (0.83, 0.67),
        (0.89, 0.78),
        (0.90, 0.72),
        (1, 0.64),
    ],
    "tyrannosaur": [
        (0.30, 0.65),
        (0.46, 0.67),
        (0.65, 0.64),
        (0.73, 0.70),
        (0.80, 0.83),
        (0.83, 0.76),
        (1, 0.72),
    ],
    "ceratopsian": [
        (0.28, 0.48),
        (0.42, 0.61),
        (0.60, 0.56),
        (0.66, 0.57),
        (0.72, 0.59),
        (0.77, 0.51),
        (0.91, 0.39),
    ],
    "stegosaur": [
        (0.42, 0.55),
        (0.55, 0.53),
        (0.74, 0.42),
        (0.81, 0.44),
        (0.91, 0.51),
        (0.93, 0.48),
        (1, 0.46),
    ],
    "raptor": [
        (0.55, 0.72),
        (0.71, 0.67),
        (0.84, 0.64),
        (0.90, 0.71),
        (0.95, 0.83),
        (0.965, 0.81),
        (0.98, 0.88),
    ],
    "sauropod": [
        (0.32, 0.25),
        (0.43, 0.27),
        (0.61, 0.37),
        (0.75, 0.58),
        (0.91, 0.91),
        (0.94, 0.93),
        (1, 0.94),
    ],
    "theropod": [
        (0.41, 0.74),
        (0.60, 0.69),
        (0.73, 0.68),
        (0.78, 0.75),
        (0.83, 0.84),
        (0.86, 0.76),
        (1, 0.77),
    ],
    "spinosaur": [
        (0.43, 0.41),
        (0.56, 0.44),
        (0.73, 0.47),
        (0.82, 0.56),
        (0.87, 0.76),
        (0.90, 0.79),
        (1, 0.85),
    ],
}
# Foot centres for the negative and positive X sides respectively. Each tuple
# gives lateral and longitudinal fractions, separately for legs in different poses.
FEET = {
    "hadrosaur": [(0.23, 0.58), (0.77, 0.58), (0.24, 0.77), (0.75, 0.77)],
    "tyrannosaur": [(0.21, 0.50), (0.80, 0.36)],
    "ceratopsian": [(0.18, 0.39), (0.81, 0.38), (0.20, 0.62), (0.81, 0.61)],
    "stegosaur": [(0.18, 0.55), (0.86, 0.54), (0.26, 0.77), (0.79, 0.69)],
    "raptor": [(0.13, 0.76), (0.34, 0.77)],
    "sauropod": [(0.22, 0.36), (0.76, 0.45), (0.34, 0.59), (0.71, 0.68)],
    "theropod": [(0.26, 0.66), (0.73, 0.50)],
    "spinosaur": [(0.27, 0.51), (0.73, 0.58)],
}


def skeleton(model, v):
    lo = v.min(0)
    span = np.ptp(v, axis=0)
    unit = (v - lo) / span
    joints = {}
    segments = []

    def point(z, y, x=None):
        # The feathered raptor turns its head and tail out of the sagittal plane.
        if x is None:
            near = (abs(unit[:, 2] - z) < 0.035) & (abs(unit[:, 1] - y) < 0.13)
            x = np.median(unit[near, 0]) if near.any() else 0.5
        return lo + np.array([x, y, z]) * span

    def bone(name, parent, start, end):
        joints[name] = (parent, start)
        segments.append((start, end))

    root, hip, chest, neck, skull, hinge, nose = [point(*p) for p in SPINES[model]]
    bone("body", None, hip, chest)
    tail = [root]
    for f in [0.68, 0.41, 0.19, 0.014]:
        z = SPINES[model][0][0] * f
        near = unit[abs(unit[:, 2] - z) < 0.015]
        tail.append(point(z, np.median(near[:, 1]), np.median(near[:, 0])))
    for i in range(4):
        bone(f"tail{i + 1}", "body" if i == 0 else f"tail{i}", tail[i], tail[i + 1])
    bone("neck1", "body", chest, neck)
    bone("neck2", "neck1", neck, skull)
    bone("head", "neck2", skull, nose)
    jaw_tip = nose.copy()
    jaw_tip[1] -= span[1] * 0.05
    bone("jaw", "head", hinge, jaw_tip)
    legs = []
    for i, (x, z) in enumerate(FEET[model]):
        front = i >= 2
        side = ["R", "L"][i % 2]
        tag = (("front_" if front else "hind_") if len(FEET[model]) == 4 else "") + side
        anchor = chest if front else hip
        start = anchor.copy()
        start[0] = lo[0] + x * span[0]
        ankle = point(z, 0.09 if model != "sauropod" else 0.045, x)
        # Follow the lower limb above this particular ankle in the asymmetric rest pose.
        mid_y = (start[1] - lo[1]) / span[1] * 0.51
        mask = (abs(unit[:, 1] - mid_y) < 0.035) & (abs(unit[:, 0] - x) < 0.15)
        candidates = unit[mask & (abs(unit[:, 2] - z) < 0.085)]
        knee = point(np.median(candidates[:, 2]) if len(candidates) else z, mid_y, x)
        toe = point(z + (0.018 if front else 0.032), 0.016, x)
        bone("thigh_" + tag, "body", start, knee)
        bone("shin_" + tag, "thigh_" + tag, knee, ankle)
        bone("foot_" + tag, "shin_" + tag, ankle, toe)
        legs.append(tag)
    if len(legs) == 2:
        for side, direction in [("R", -1), ("L", 1)]:
            x = (chest[0] - lo[0]) / span[0] + 0.27 * direction
            z, y = SPINES[model][2]
            shoulder = point(z, y, x)
            elbow = point(z - 0.018, y * 0.70, x)
            hand = point(z + 0.025, y * 0.38, x)
            bone("arm_" + side, "body", shoulder, elbow)
            bone("forearm_" + side, "arm_" + side, elbow, hand)
    return joints, segments, legs


def bind(v, triangles, segments):
    from scipy.sparse import coo_matrix, diags

    # Start with segment distances. Diffuse across welded triangle edges so UV
    # seams stay closed, while neighbouring feet retain independent influences.
    unique, inverse = np.unique(v.round(5), axis=0, return_inverse=True)
    distances = []
    for a, b in segments:
        ab = b - a
        t = np.clip(((unique - a) @ ab) / (ab @ ab), 0.04, 0.96)
        distances.append(np.linalg.norm(unique - (a + t[:, None] * ab), axis=1))
    distances = np.array(distances).T
    radius = np.ptp(v[:, 2]) * 0.014
    weights = (distances**2 + radius**2) ** -2.8
    weights /= weights.sum(1, keepdims=True)
    faces = inverse[triangles.reshape(-1, 3)]
    edges = faces[:, [0, 1, 2]].ravel(), faces[:, [1, 2, 0]].ravel()
    graph = coo_matrix((np.ones(len(edges[0])), edges), shape=(len(unique), len(unique))).tocsr()
    graph = graph + graph.T
    graph = diags(1 / np.maximum(np.asarray(graph.sum(1)).ravel(), 1)) @ graph
    for _ in range(8):
        weights = 0.55 * weights + 0.45 * (graph @ weights)
    top = np.argsort(-weights, axis=1)[:, :4]
    w = np.take_along_axis(weights, top, axis=1)
    return top[inverse], (w / w.sum(1, keepdims=True))[inverse]


def write_model(model, path, output):
    doc, v, normals, uv, indices, images = read_mesh(path)
    if model == "raptor":
        v /= 0.42  # Dinosaur.size() applies the species scale on spawn.
    elif model == "tyrannosaur":
        v *= 11.373 / np.ptp(v[:, 2])
    v[:, 1] -= v[:, 1].min()
    joints, segments, legs = skeleton(model, v)
    # Put the gameplay pivot at the hips rather than halfway along a long tail.
    center = joints["body"][1].copy()
    center[1] = 0
    v -= center
    ids, weights = bind(v + center, indices, segments)
    names = list(joints)
    binary = bytearray()
    views, accessors = [], []

    def accessor(data, dtype, component, shape, bounds=False):
        a = np.asarray(data, dtype=dtype)
        binary.extend(bytes(-len(binary) % 4))
        start = len(binary)
        binary.extend(a.tobytes())
        views.append(dict(buffer=0, byteOffset=start, byteLength=a.nbytes))
        item = dict(bufferView=len(views) - 1, componentType=component, count=len(a), type=shape)
        if bounds:
            item.update(min=np.atleast_1d(a.min(0)).tolist(), max=np.atleast_1d(a.max(0)).tolist())
        accessors.append(item)
        return len(accessors) - 1

    nodes = []
    for name, (parent, p) in joints.items():
        nodes.append(dict(name=name, translation=(p - (joints[parent][1] if parent else center)).tolist()))
        if parent:
            nodes[names.index(parent)].setdefault("children", []).append(len(nodes) - 1)
    inv_bind = np.tile(np.eye(4), (len(nodes), 1, 1))
    for i, (_, p) in enumerate(joints.values()):
        inv_bind[i, 3, :3] = center - p  # glTF stores MAT4 in column-major order.
    skin = dict(
        joints=list(range(len(nodes))),
        skeleton=0,
        inverseBindMatrices=accessor(inv_bind, "<f4", 5126, "MAT4"),
    )
    attrs = dict(
        POSITION=accessor(v, "<f4", 5126, "VEC3", True),
        NORMAL=accessor(normals, "<f4", 5126, "VEC3"),
        TEXCOORD_0=accessor(uv, "<f4", 5126, "VEC2"),
        JOINTS_0=accessor(ids, "u1", 5121, "VEC4"),
        WEIGHTS_0=accessor(weights, "<f4", 5126, "VEC4"),
    )
    mesh = dict(
        primitives=[dict(attributes=attrs, material=0, indices=accessor(indices, "<u2", 5123, "SCALAR"))]
    )
    assert indices.max() < 65536
    nodes.append(dict(name="Hide", mesh=0, skin=0))
    animations = []
    # Limb clips run on the simulation clock. The Godot controller layers gaze,
    # feeding, calls, breathing, banking, rest and death on the remaining bones.
    times = np.linspace(0, 1, 33)
    time_accessor = accessor(times, "<f4", 5126, "SCALAR", True)
    for clip, amplitude, duty in [("walk", 0.36, 0.63), ("run", 0.63, 0.44)]:
        channels, samplers = [], []

        def track(name, angles):
            keys = Rotation.from_rotvec(np.outer(angles, [1, 0, 0])).as_quat()
            samplers.append(
                dict(input=time_accessor, output=accessor(keys, "<f4", 5126, "VEC4"), interpolation="LINEAR")
            )
            channels.append(
                dict(sampler=len(samplers) - 1, target=dict(node=names.index(name), path="rotation"))
            )

        for tag in legs:
            phase = (0 if tag.endswith("L") else 0.5) + (0.25 if tag.startswith("front") else 0)
            t = (times + phase) % 1
            # A steady backward sweep during stance, eased recovery with knee
            # flexion and toe clearance during swing. The runtime scales cadence by the fitted hip height.
            swing = np.clip((t - duty) / (1 - duty), 0, 1)
            step = np.where(t < duty, -np.cos(np.pi * t / duty), np.cos(np.pi * swing))
            lift = np.sin(np.pi * swing) ** 2
            thigh = amplitude * step
            shin = amplitude * (1.35 if tag.startswith("front") else 1.75) * lift
            track("thigh_" + tag, thigh)
            track("shin_" + tag, shin)
            track("foot_" + tag, -thigh - shin + 0.3 * amplitude * lift)
        animations.append(dict(name=clip, samplers=samplers, channels=channels))
    mat = doc["materials"][0]
    pbr = mat["pbrMetallicRoughness"]
    slots = [
        ("albedo", pbr["baseColorTexture"]),
        ("normal", mat["normalTexture"]),
        ("orm", pbr["metallicRoughnessTexture"]),
    ]
    uris = []
    for suffix, tex in slots:
        img = Image.open(io.BytesIO(images[doc["textures"][tex["index"]]["source"]])).convert("RGB")
        img.thumbnail((1536, 1536), Image.Resampling.LANCZOS)
        name = f"{model}_{suffix}.png"
        img.save(output / name)
        uris.append(dict(uri=name))
    material = dict(
        name=model,
        doubleSided=mat.get("doubleSided", False),
        normalTexture=dict(index=1),
        pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicRoughnessTexture=dict(index=2)),
    )
    binary.extend(bytes(-len(binary) % 4))
    asset = dict(doc["asset"], generator="Dinosaur Park creature rig builder")
    out = dict(
        asset=asset,
        nodes=nodes,
        meshes=[mesh],
        animations=animations,
        skins=[skin],
        scenes=[dict(nodes=[0, len(nodes) - 1])],
        scene=0,
        buffers=[dict(byteLength=len(binary))],
        bufferViews=views,
        accessors=accessors,
        materials=[material],
        images=uris,
        textures=[dict(source=i) for i in range(3)],
    )
    data = json.dumps(out, separators=(",", ":")).encode()
    data += b" " * (-len(data) % 4)
    length = 28 + len(data) + len(binary)
    (output / (model + ".glb")).write_bytes(
        struct.pack("<4sIII4s", b"glTF", 2, length, len(data), b"JSON")
        + data
        + struct.pack("<I4s", len(binary), b"BIN\0")
        + binary
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sources", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(exist_ok=True, parents=True)
    for key, filename in FILES.items():
        write_model(key, args.sources / (filename + ".glb"), args.output)
