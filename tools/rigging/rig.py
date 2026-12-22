"""Bind the approved single-mesh GLBs to the park's runtime animation skeleton.

Run with Python 3, numpy, scipy and Pillow. Input is the directory containing
the selected source GLBs (all twelve by default). Output is the game's assets/models directory.

    python tools/rigging/rig.py SOURCE_DIR assets/models [names...]

Without the source meshes, --rerig binds the models already in the output
directory again (same mesh and textures, new skeleton, weights and clips):

    python tools/rigging/rig.py --rerig assets/models [names...]

Afterward rebuild the model packs with python3 data/models.py rebuild
and check animation contacts with tools/models.sh --check.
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

import eyes
import hock
import mouth

FILES = {
    "hadrosaur": "Edmontosaurus",
    "tyrannosaur": "T-rex",
    "ceratopsian": "Triceratops",
    "stegosaur": "Stegosaurus",
    "raptor": "Deinonychus",
    "sauropod": "Brachiosaurus",
    "theropod": "Allosaurus",
    "spinosaur": "Spinosaurus",
    # Generated with fal and reduced by fit.py (2026-12-10).
    "crocodilian": "Deinosuchus",
    "ankylosaur": "Ankylosaurus",
    # 2026-12-11. The pterosaur walks on its folded wings: its "front legs".
    "thescelosaur": "Thescelosaurus",
    "pterosaur": "Quetzalcoatlus",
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
    if "skins" in doc:
        # A model this script wrote: the mesh node sits beside its skeleton.
        i = [n for n, node in enumerate(doc["nodes"]) if "mesh" in node][0]
    else:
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
    images = [view(img["bufferView"]) for img in doc["images"] if "bufferView" in img]
    return doc, verts, normals, array(attr["TEXCOORD_0"]), array(prim["indices"]), images


# Landmarks measured on each source silhouette. Each pair is (fraction of
# nose-to-tail length from the tail tip, fraction of total height above ground).
# Tail root, pelvis, shoulder, mid-neck, skull base, jaw hinge, snout.
SPINES = {
    "hadrosaur": [
        (0.36, 0.68),
        (0.53, 0.7),
        (0.735, 0.62),
        (0.8, 0.68),
        (0.865, 0.87),
        (0.89, 0.84),
        (1, 0.83),
    ],
    "tyrannosaur": [
        (0.47, 0.66),
        (0.58, 0.68),
        (0.755, 0.7),
        (0.81, 0.77),
        (0.865, 0.89),
        (0.878, 0.815),
        (1, 0.9),
    ],
    "ceratopsian": [
        (0.3, 0.55),
        (0.44, 0.6),
        (0.68, 0.55),
        (0.76, 0.53),
        (0.81, 0.56),
        (0.835, 0.48),
        (0.97, 0.45),
    ],
    "stegosaur": [
        (0.4, 0.55),
        (0.54, 0.52),
        (0.765, 0.45),
        (0.845, 0.46),
        (0.905, 0.475),
        (0.93, 0.45),
        (1, 0.45),
    ],
    "raptor": [
        (0.56, 0.62),
        (0.66, 0.64),
        (0.81, 0.67),
        (0.855, 0.80),
        (0.885, 0.92),
        (0.895, 0.89),
        (1, 0.91),
    ],
    "sauropod": [
        (0.40, 0.35),
        (0.465, 0.39),
        (0.66, 0.45),
        (0.815, 0.66),
        (0.945, 0.96),
        (0.95, 0.947),
        (1, 0.955),
    ],
    "theropod": [
        (0.50, 0.68),
        (0.595, 0.68),
        (0.76, 0.70),
        (0.82, 0.79),
        (0.875, 0.90),
        (0.885, 0.87),
        (1, 0.87),
    ],
    "spinosaur": [
        (0.42, 0.53),
        (0.555, 0.54),
        (0.73, 0.56),
        (0.8, 0.64),
        (0.855, 0.79),
        (0.868, 0.755),
        (1, 0.81),
    ],
    "crocodilian": [
        (0.52, 0.66),
        (0.57, 0.68),
        (0.78, 0.66),
        (0.83, 0.66),
        (0.87, 0.68),
        (0.885, 0.58),
        (1, 0.62),
    ],
    "ankylosaur": [
        (0.37, 0.62),
        (0.51, 0.66),
        (0.76, 0.60),
        (0.82, 0.61),
        (0.87, 0.63),
        (0.90, 0.52),
        (1, 0.50),
    ],
    "thescelosaur": [
        (0.41, 0.64),
        (0.57, 0.63),
        (0.74, 0.64),
        (0.83, 0.71),
        (0.87, 0.91),
        (0.905, 0.88),
        (1, 0.89),
    ],
    # No tail to speak of: the tail bones lie in the rump and the folded wing tips.
    "pterosaur": [
        (0.12, 0.40),
        (0.18, 0.39),
        (0.46, 0.47),
        (0.53, 0.69),
        (0.62, 0.955),
        (0.69, 0.83),
        (0.99, 0.68),
    ],
}
# Foot centers for the negative and positive X sides respectively. Each tuple
# gives lateral and longitudinal fractions, separately for legs in different poses.
FEET = {
    "hadrosaur": [(0.19, 0.505), (0.80, 0.505), (0.232, 0.728), (0.771, 0.728)],
    "tyrannosaur": [(0.17, 0.585), (0.83, 0.585)],
    "ceratopsian": [(0.19, 0.435), (0.81, 0.435), (0.235, 0.675), (0.775, 0.675)],
    "stegosaur": [(0.19, 0.53), (0.85, 0.53), (0.244, 0.775), (0.777, 0.775)],
    "raptor": [(0.19, 0.66), (0.81, 0.66)],
    "sauropod": [(0.16, 0.469), (0.85, 0.469), (0.23, 0.665), (0.80, 0.665)],
    "theropod": [(0.18, 0.59), (0.82, 0.59)],
    "spinosaur": [(0.19, 0.545), (0.79, 0.545)],
    "crocodilian": [(0.14, 0.565), (0.86, 0.565), (0.14, 0.775), (0.86, 0.775)],
    "ankylosaur": [(0.22, 0.515), (0.78, 0.515), (0.23, 0.775), (0.77, 0.775)],
    "thescelosaur": [(0.30, 0.58), (0.70, 0.58)],
    "pterosaur": [(0.27, 0.18), (0.73, 0.18), (0.09, 0.59), (0.92, 0.59)],
}


# Shoulder, elbow and hand of the bipeds whose arms are not where the default
# lengths put them, as (z, y) fractions like SPINES.
ARMS = {
    "tyrannosaur": [(0.755, 0.60), (0.742, 0.53), (0.765, 0.44)],
    "spinosaur": [(0.715, 0.50), (0.705, 0.42), (0.735, 0.28)],
}


def foot_tags(model):
    return ("R", "L") if len(FEET[model]) == 2 else ("hind_R", "hind_L", "front_R", "front_L")


def skeleton(model, v):
    lo = v.min(0)
    span = np.ptp(v, axis=0)
    unit = (v - lo) / span
    joints = {}
    segments = []

    def point(z, y, x=None):
        if x is None:
            near = (abs(unit[:, 2] - z) < 0.035) & (abs(unit[:, 1] - y) < 0.13)
            x = np.median(unit[near, 0]) if near.any() else 0.5
        return lo + np.array([x, y, z]) * span

    def spine(z, y):
        # The trunk's joints lie on the centreline: halfway across the back
        # above them. (A median of the vertices is pulled toward whichever
        # leg or arm has the denser mesh: it put the Tyrannosaurus's body bone
        # in its right hip, so the animal rolled and turned about one leg.)
        back = unit[(abs(unit[:, 2] - z) < 0.035) & (unit[:, 1] > y) & (unit[:, 1] < y + 0.13)]
        if len(back) < 8:
            return point(z, y)
        return point(z, y, (back[:, 0].min() + back[:, 0].max()) / 2)

    def bone(name, parent, start, end):
        joints[name] = (parent, start)
        segments.append((start, end))

    root, hip, chest, neck, skull, hinge, nose = [spine(*p) for p in SPINES[model]]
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
    for i, (tag, (x, z)) in enumerate(zip(foot_tags(model), FEET[model], strict=True)):
        front = i >= 2
        side = ["R", "L"][i % 2]
        anchor = chest if front else hip
        start = anchor.copy()
        # Hips and shoulders the same distance either side of the spine.
        pair = FEET[model][i - i % 2 : i - i % 2 + 2]
        start[0] += (pair[1][0] - pair[0][0]) * span[0] / 2 * (1 if side == "L" else -1)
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
        # Arms hang either side of the chest, as far out as the trunk is wide
        # (the whole model's width would count a head or tail turned aside).
        trunk = unit[(unit[:, 2] > SPINES[model][1][0]) & (unit[:, 2] < SPINES[model][2][0])]
        reach = 0.27 * np.ptp(trunk[:, 0])
        for side, direction in [("R", -1), ("L", 1)]:
            x = (chest[0] - lo[0]) / span[0] + reach * direction
            z, y = SPINES[model][2]
            shoulder = point(z, y, x)
            elbow = point(z - 0.018, y * 0.70, x)
            hand = point(z + 0.025, y * 0.38, x)
            if model in ARMS:
                placed = []
                for z, y in ARMS[model]:
                    near = unit[(abs(unit[:, 2] - z) < 0.012) & (abs(unit[:, 1] - y) < 0.03), 0]
                    near = near[(near - x) * direction > -0.2]
                    placed.append(point(z, y, np.median(np.sort(near * direction)[-max(len(near) // 3, 1) :]) * direction))
                shoulder, elbow, hand = placed
            bone("arm_" + side, "body", shoulder, elbow)
            bone("forearm_" + side, "arm_" + side, elbow, hand)
    return joints, segments, legs


# Clip, half the stride as the leg's swing from the hip (radians), the share of
# the cycle a foot is on the ground, and the speed factor DinoModel plays it at.
GAITS = [("walk", 0.36, 0.63, 1.0), ("run", 0.63, 0.44, 2.0)]
# A forty-ton animal never leaves the ground: it walks with longer stances and
# only walks faster when it hurries. The rows match `walk` and `run` of its
# Profile in src/presentation/animation/dino_rig.zig.
OWN_GAITS = {"sauropod": [("walk", 0.39, 0.70, 1.0), ("run", 0.47, 0.58, 1.75)]}
KEYS = 65
# The body's rise and fall over a step, as DinoModel.animate() adds it
# ("bob"): keep the two in step or planted feet sink and float.
BOB = 0.07 / 2.6
# How far a planted leg may lengthen (its knee and ankle slide along the bone)
# to keep its foot on the ground before the foot lifts instead.
STRETCH = 1.14


def center_of_mass(v, triangles):
    a, b, c = (v[triangles.reshape(-1, 3)[:, k]].astype(float) for k in range(3))
    volume = np.einsum("ij,ij->i", a, np.cross(b, c))
    return ((a + b + c) / 4 * volume[:, None]).sum(0) / volume.sum()


def stride(times, tag, rest, amplitude, duty, speed, stride_hip, balance):
    """One leg's cycle: thigh, shin and foot angles about X and the leg's stretch.

    The source meshes stand mid-stride, each leg in a different pose, so a
    swing about the rest pose makes every animal limp. Instead both legs of a
    pair follow the same path of the ankle past the hip: planted, it moves back
    along the ground at the animal's speed; lifted, it swings forward with the
    knee bent. Each leg turns to that path from wherever it was modeled, and
    is stretched to fit: its knee and ankle slide along the bones.
    """
    front = tag.startswith("front")
    # A front foot lands a quarter cycle after the hind foot on its side, the
    # order elephants walk in and sauropod trackways show.
    phase = (0 if tag.endswith("L") else 0.5) + (0.75 if front else 0)
    t = (times + phase) % 1
    drop = np.mean([r[0][1] - r[2][1] for r in rest.values()])  # hip above ankle
    # Mid-stance where the pair stands as modeled; bipeds halfway from there
    # to under the center of mass (all the way turns the legs far from the
    # pose they were bound in). Never so far from under the hip that a
    # walking leg cannot reach both ends of its step.
    center = np.mean([r[2][2] - r[0][2] for r in rest.values()])
    if balance is not None:
        center = (center + balance) / 2
    center = np.clip(center, -0.12 * drop, 0.12 * drop)
    half = stride_hip * np.sin(amplitude)  # DinoModel's cadence assumes this stride
    swing = np.clip((t - duty) / (1 - duty), 0, 1)
    ahead = center + half * np.where(t < duty, 1 - 2 * t / duty, -np.cos(np.pi * swing))
    lift = np.sin(np.pi * swing) ** 2
    bob = (abs(np.sin(2 * np.pi * times)) - 0.6) * BOB * speed * stride_hip
    height = drop + bob
    planted = np.minimum(np.hypot(height, ahead), STRETCH * drop)
    # Lifted, the ankle clears the ground by what bending a straight leg of
    # the pair's proportions would shorten it (the knee angles the clips had
    # before), and half as much again for the drooping toes.
    share = np.mean([(r[0][1] - r[1][1]) / (r[0][1] - r[2][1]) for r in rest.values()])
    flex = amplitude * (1.35 if front else 1.75) * lift
    shorter = np.sqrt(share**2 + (1 - share) ** 2 + 2 * share * (1 - share) * np.cos(flex))
    height = height - 1.5 * drop * (1 - shorter)
    length = np.minimum(np.hypot(height, ahead), STRETCH * drop)
    lean = np.arctan2(-ahead, height)  # about +X: positive puts the foot behind
    # This leg, bent or slanted as it was modeled: bend its knee until it is
    # as much shorter as the lift asks, turn it to point at the ankle's place
    # and stretch it for the rest.
    hip, knee, ankle = rest[tag]
    upper, lower = (knee - hip)[1:], (ankle - knee)[1:]  # (y, z)
    l1, l2, l0 = np.hypot(*upper), np.hypot(*lower), np.hypot(*(upper + lower))
    cos_knee = ((length / planted * l0) ** 2 - l1**2 - l2**2) / (2 * l1 * l2)
    bend = np.arccos(np.clip(cos_knee, -1, 1)) - np.arccos(np.clip((l0**2 - l1**2 - l2**2) / (2 * l1 * l2), -1, 1))
    bend = np.maximum(bend, 0)
    reach_y = upper[0] + lower[0] * np.cos(bend) - lower[1] * np.sin(bend)
    reach_z = upper[1] + lower[0] * np.sin(bend) + lower[1] * np.cos(bend)
    thigh = lean - np.arctan2(-reach_z, -reach_y)
    # The sole stays as modeled (flat) on the ground; toes droop in the swing.
    foot = -thigh - bend + 0.3 * amplitude * lift
    return thigh, bend, foot, length / np.hypot(reach_y, reach_z)


def bind(v, triangles, segments):
    from scipy.sparse import coo_matrix, diags

    # Start with segment distances. Diffuse across welded triangle edges so UV
    # seams stay closed, while neighboring feet retain independent influences.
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


# Hides to calm. The generated Tyrannosaurus came out flaky: raised scabs in
# the mesh, pale and gray patches with hard, dark-edged borders in the color,
# sharp strokes in the normal map and a wet shine.
#   smooth  rounds of mesh smoothing (the silhouette's lumps)
#   blend   rounds of spreading the color over the surface (the patch borders)
#   mute    how far the broad color is pulled toward the animal's overall color
#   fine    how much of the texture's own fine light and dark is kept
#   bump    what is left of the normal map's strength
#   rough   least roughness
# Heads, hands and feet are left as they are (eyes, teeth, claws).
HIDE = {}  # the first Tyrannosaurus: dict(smooth=10, blend=10, mute=0.2, fine=0.4, bump=0.4, rough=0.82)
KEEP = ("head", "jaw", "foot_", "forearm_")
# Gamma on a source's color picture. These two came out so pale that the
# park's noon sun washed their patterns out.
TONE = {"ceratopsian": 1.4, "stegosaur": 1.25}
# Red, green and blue gains on it. The park's blue shade turned a neutral gray
# hide mauve, so a gray animal's picture has to lean toward olive.
GAIN = {"sauropod": (0.98, 1.05, 0.80)}


def raster(uv, triangles, size):
    """Which triangle covers each texel, and where in it: (triangle or -1, three weights)."""
    owner = np.full((size, size), -1, np.int32)
    bary = np.zeros((size, size, 3), np.float32)
    corners = uv[triangles.reshape(-1, 3)] * size - 0.5
    for i, (a, b, c) in enumerate(corners):
        lo = np.maximum(np.floor(np.minimum(np.minimum(a, b), c)).astype(int) - 1, 0)
        hi = np.minimum(np.ceil(np.maximum(np.maximum(a, b), c)).astype(int) + 2, size)
        det = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
        if hi[0] <= lo[0] or hi[1] <= lo[1] or abs(det) < 1e-9:
            continue
        x, y = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1]))
        w1 = ((x - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (y - a[1])) / det
        w2 = ((b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1])) / det
        w0 = 1 - w1 - w2
        # Half a texel over the edge, so no seam is left uncovered.
        margin = 0.75 * max(np.linalg.norm(b - a), np.linalg.norm(c - b), np.linalg.norm(a - c)) / abs(det)
        inside = (w0 > -margin) & (w1 > -margin) & (w2 > -margin)
        closer = inside & ((owner[y, x] < 0) | (np.minimum(np.minimum(w0, w1), w2) > 0))
        owner[y[closer], x[closer]] = i
        bary[y[closer], x[closer]] = np.clip(np.stack([w0, w1, w2], -1)[closer], 0, 1)
    bary /= np.maximum(bary.sum(-1, keepdims=True), 1e-9)
    return owner, bary


def calm_hide(v, normals, uv, indices, keep, textures, smooth, blend, mute, fine, bump, rough):
    """Make a flaky hide continuous. keep: per vertex, 1 where nothing may change."""
    from scipy.ndimage import distance_transform_edt
    from scipy.sparse import coo_matrix, diags

    unique, inverse = np.unique(v.round(5), axis=0, return_inverse=True)
    inverse = inverse.ravel()
    faces = inverse[indices.reshape(-1, 3)]
    edges = faces[:, [0, 1, 2]].ravel(), faces[:, [1, 2, 0]].ravel()
    graph = coo_matrix((np.ones(len(edges[0])), edges), shape=(len(unique), len(unique))).tocsr()
    graph = ((graph + graph.T) > 0).astype(float)
    graph = diags(1 / np.maximum(np.asarray(graph.sum(1)).ravel(), 1)) @ graph

    def weld(values):  # the mean over the vertices that share a place
        total = np.zeros((len(unique),) + values.shape[1:])
        np.add.at(total, inverse, values)
        return total / np.bincount(inverse, minlength=len(unique)).reshape((-1,) + (1,) * (values.ndim - 1))

    change = 1 - np.clip(weld(keep) * 1.5, 0, 1)
    for _ in range(4):
        change = np.minimum(change, 0.5 * change + 0.5 * (graph @ change))
    # The mesh: Taubin smoothing (in, then out again, so it does not shrink).
    points = weld(v.astype(float))
    for _ in range(smooth):
        for step in (0.5, -0.53):
            points += step * change[:, None] * (graph @ points - points)
    a, b, c = (points[faces[:, k]] for k in range(3))
    facing = np.zeros_like(points)
    for k in range(3):
        np.add.at(facing, faces[:, k], np.cross(b - a, c - a))
    facing /= np.maximum(np.linalg.norm(facing, axis=1, keepdims=True), 1e-12)
    was = weld(normals.astype(float))
    turned = was + (facing - was) * change[:, None]
    turned /= np.maximum(np.linalg.norm(turned, axis=1, keepdims=True), 1e-12)
    v = points[inverse].astype(np.float32)
    normals = turned[inverse].astype(np.float32)

    # The color: each vertex takes the mean color of the texture round it,
    # that is spread over the surface (across the texture's seams), and the
    # texture's own light and dark is put back on top, toned down.
    size = textures["albedo"].size[0]
    owner, bary = raster(uv, indices, size)
    covered = owner >= 0
    corner = indices.reshape(-1, 3)[owner[covered]]  # texel -> its three vertices
    weight = bary[covered]
    albedo = np.asarray(textures["albedo"], float) / 255
    texel = albedo[covered]
    total = np.zeros((len(unique), 3))
    share = np.zeros(len(unique))
    for k in range(3):
        np.add.at(total, inverse[corner[:, k]], texel * weight[:, k : k + 1])
        np.add.at(share, inverse[corner[:, k]], weight[:, k])
    local = total / np.maximum(share, 1e-9)[:, None]
    local[share < 1e-9] = local[share >= 1e-9].mean(0)
    broad = local.copy()
    for _ in range(blend):
        broad = 0.5 * broad + 0.5 * (graph @ broad)
    overall = (broad * change[:, None]).sum(0) / change.sum()
    broad += (overall - broad) * mute

    def spread(values):  # per welded vertex -> per covered texel
        return sum(values[inverse[corner[:, k]]] * weight[:, k : k + 1] for k in range(3))

    amount = spread(change[:, None])
    detail = np.clip(texel / np.maximum(spread(local), 0.02), 0.8, 1.2) ** fine
    albedo[covered] = texel + (np.clip(spread(broad) * detail, 0, 1) - texel) * amount
    bumps = np.asarray(textures["normal"], float) / 127.5 - 1
    slope = bumps[covered]
    slope[:, :2] *= 1 + (bump - 1) * amount
    slope[:, 2] = np.sqrt(np.maximum(1 - (slope[:, :2] ** 2).sum(1), 0.01))
    bumps[covered] = slope / np.linalg.norm(slope, axis=1, keepdims=True)
    orm = np.asarray(textures["orm"], float) / 255
    gloss = orm[covered]
    gloss[:, 1] += (np.maximum(gloss[:, 1], rough) - gloss[:, 1]) * amount[:, 0]
    orm[covered] = gloss
    # Texels no triangle uses take the nearest used one, so mipmaps and
    # filtering do not pull the old colors in along the seams.
    near = distance_transform_edt(~covered, return_distances=False, return_indices=True)
    out = {}
    for name, image in (("albedo", albedo), ("normal", bumps * 0.5 + 0.5), ("orm", orm)):
        out[name] = Image.fromarray(np.uint8(np.clip(image[near[0], near[1]] * 255 + 0.5, 0, 255)))
    return v, normals, out


# Quadrupeds whose legs let go of the back: at the height of the hip or
# shoulder joint the leg carries the skin, this share of the animal's height
# above it no more. Without it a step drags the spine, the plates and the
# frill along (item-223).
BACK_FREE = {"ceratopsian": 0.12, "hadrosaur": 0.14, "stegosaur": 0.12, "sauropod": 0.08}
# And of the belly: skin above this height that lies farther from a leg than
# (from, to), all as shares of the height and the length, stays with the body.
# Without it every step tugs the belly between the legs up and down, and an
# animal lying down holds it off the ground.
BELLY_FREE = {"sauropod": (0.205, 0.03, 0.075)}
# Bony parts that belong to the skull: everything ahead of this line, as
# (z, y) fractions from the bottom up, and how wide it blends.
SKULL = {"ceratopsian": ([(0.790, 0.56), (0.775, 0.62), (0.735, 0.76), (0.730, 1.0)], 0.012)}


def settle(model, joints, v, ids, weights):
    """Take the back from the legs and give the frill to the head."""
    names = list(joints)
    full = np.zeros((len(v), len(names)))
    np.put_along_axis(full, ids.astype(int), weights, axis=1)
    lo, span = v.min(0), np.ptp(v, axis=0)
    for i, name in enumerate(names):
        if name.startswith("thigh_") and model in BACK_FREE:
            t = np.clip((v[:, 1] - joints[name][1][1]) / (BACK_FREE[model] * span[1]), 0, 1)
            taken = full[:, i] * t * t * (3 - 2 * t)
            full[:, i] -= taken
            full[:, names.index("body")] += taken
    if model in BELLY_FREE:
        floor, near, far = BELLY_FREE[model]
        for i, name in enumerate(names):
            if name.startswith(("thigh_", "shin_")):
                foot = joints["foot_" + name.split("_", 1)[1]][1]
                inward = np.maximum(0, abs(foot[0]) - v[:, 0] * np.sign(foot[0]))
                t = np.clip((np.hypot(v[:, 2] - foot[2], inward) / span[2] - near) / (far - near), 0, 1)
                taken = full[:, i] * t * t * (3 - 2 * t) * np.clip(((v[:, 1] - lo[1]) / span[1] - floor) / 0.02, 0, 1)
                full[:, i] -= taken
                full[:, names.index("body")] += taken
    if model in SKULL:
        line, blend = SKULL[model]
        z, y = np.array(line).T
        unit = (v - lo) / span
        t = np.clip((unit[:, 2] - np.interp(unit[:, 1], y, z)) / blend + 0.5, 0, 1) * (unit[:, 1] > y[0])
        full *= 1 - t[:, None]
        full[:, names.index("head")] += t
    top = np.argsort(-full, axis=1)[:, :4]
    w = np.take_along_axis(full, top, axis=1)
    return top, w / w.sum(1, keepdims=True)


def bind_rest(model, v, indices):
    """Center grounded vertices in place. Joints and segments stay in source coordinates."""
    joints, segments, legs = skeleton(model, v)
    # Put the gameplay pivot at the hips rather than halfway along a long tail.
    center = joints["body"][1].copy()
    center[1] = 0
    v -= center
    ids, weights = bind(v + center, indices, segments)
    if model in BACK_FREE or model in SKULL:
        ids, weights = settle(model, joints, v + center, ids, weights)
    return joints, segments, legs, center, ids, weights


def write_model(model, path, output, rigged=False):
    doc, v, normals, uv, indices, images = read_mesh(path)
    if rigged:
        pass  # scaled when it was first built
    elif model == "raptor":
        v /= 0.42  # Dinosaur.size() applies the species scale on spawn.
    elif model == "tyrannosaur":
        v *= 11.373 / np.ptp(v[:, 2])
    v[:, 1] -= v[:, 1].min()
    mat = doc["materials"][0]
    pbr = mat["pbrMetallicRoughness"]
    slots = [
        ("albedo", pbr["baseColorTexture"]),
        ("normal", mat["normalTexture"]),
        ("orm", pbr["metallicRoughnessTexture"]),
    ]
    textures = {}
    for suffix, tex in slots:
        if rigged:
            textures[suffix] = Image.open(output / f"{model}_{suffix}.png").convert("RGB")
        else:
            img = Image.open(io.BytesIO(images[doc["textures"][tex["index"]]["source"]])).convert("RGB")
            img.thumbnail((1536, 1536), Image.Resampling.LANCZOS)
            if suffix == "albedo" and model in TONE:
                img = Image.fromarray(np.uint8(255 * (np.asarray(img) / 255) ** TONE[model] + 0.5))
            if suffix == "albedo" and model in GAIN:
                img = Image.fromarray(np.uint8(np.clip(np.asarray(img) * np.array(GAIN[model]) + 0.5, 0, 255)))
            textures[suffix] = img
    # A model's hide is calmed once: the mark is kept in the GLB.
    marks = dict(doc["asset"].get("extras", {}))
    calmed = model in HIDE and marks.get("hide") != "calmed"
    if calmed:
        joints, segments, legs = skeleton(model, v)
        ids, weights = bind(v, indices, segments)
        keep = np.zeros(len(v))
        for i, name in enumerate(joints):
            if name.startswith(KEEP):
                keep += np.where(ids == i, weights, 0).sum(1)
        v, normals, textures = calm_hide(v, normals, uv, indices, keep, textures, **HIDE[model])
        v[:, 1] -= v[:, 1].min()
        marks["hide"] = "calmed"
    if calmed or not rigged:
        for suffix, img in textures.items():
            img.save(output / f"{model}_{suffix}.png")
    fly = None
    if model == "pterosaur":
        # One mesh walks and flies (Matt, 2026-12-20): bind the spread
        # source, fold it for the rest pose and keep the spread as a clip.
        if rigged:
            raise SystemExit("pterosaur: rebind from the spread source (tools/rigging/wings.py), not --rerig")
        import wings

        spread = wings.skeleton()
        k = np.ptp(v[:, 2]) / wings.SOURCE_LENGTH
        ids, weights = bind(v, indices, [(s * k, e * k) for _, s, e in spread.values()])
        v, normals, folded, ids, weights, fly = wings.fold(v, normals, ids, weights, spread)
        # Stand on the hind feet (the membrane may hang lower in a bad fold).
        names_ = list(folded)
        feet = np.isin(ids[np.arange(len(ids)), weights.argmax(1)], [names_.index("foot_hind_R"), names_.index("foot_hind_L")])
        drop = np.array([0, v[feet, 1].min(), 0])
        print("pterosaur: lowest point %.2f m against the hind feet" % (v[:, 1].min() - drop[1]))
        v -= drop
        joints = {name: (parent, s - drop) for name, (parent, s, _) in folded.items()}
        segments = [(s - drop, e - drop) for _, s, e in folded.values()]
        legs = ["hind_R", "hind_L", "front_R", "front_L"]
        center = joints["body"][1].copy()
        center[1] = 0
        v -= center
    else:
        joints, segments, legs, center, ids, weights = bind_rest(model, v, indices)
    if model in eyes.EYES:
        v, normals, uv, faces, ids, weights = eyes.add_eyes(
            model, list(joints), v, normals, uv, indices.reshape(-1, 3), ids, weights, textures, marks
        )
        indices = faces.reshape(-1, 1)
    if model in mouth.MOUTHS:
        # Joints are in source coordinates here, the mesh is centered.
        placed = {name: p - center for name, (_, p) in joints.items()}
        v, normals, uv, faces, ids, weights = mouth.open_mouth(
            model, list(joints), placed, v, normals, uv, indices.reshape(-1, 3), ids, weights, textures, marks
        )
        indices = faces.reshape(-1, 1)
        joints["jaw"] = ("head", placed["jaw"] + center)
        for suffix, img in textures.items():
            img.save(output / f"{model}_{suffix}.png")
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
    # Limb clips run on the simulation clock. The controller layers gaze,
    # feeding, calls, breathing, banking, rest and death on the remaining bones.
    times = np.linspace(0, 1, KEYS)
    time_accessor = accessor(times, "<f4", 5126, "SCALAR", True)
    stride_hip = joints["thigh_" + legs[1]][1][1]  # the leg DinoModel sets its cadence by
    balance = center_of_mass(v + center, indices)[2] - joints["body"][1][2]
    print("%-12s hips %.2f m up, center of mass %+.2f m ahead of them" % (model, stride_hip, balance))
    for clip, amplitude, duty, speed in OWN_GAITS.get(model, GAITS):
        channels, samplers = [], []

        def track(name, path, keys):
            shape = "VEC4" if path == "rotation" else "VEC3"
            samplers.append(
                dict(input=time_accessor, output=accessor(keys, "<f4", 5126, shape), interpolation="LINEAR")
            )
            channels.append(dict(sampler=len(samplers) - 1, target=dict(node=names.index(name), path=path)))

        for pair in range(0, len(legs), 2):
            both = legs[pair : pair + 2]
            rest = {tag: [joints[part + tag][1] for part in ("thigh_", "shin_", "foot_")] for tag in both}
            for tag in both:
                thigh, shin, foot, slide = stride(
                    times, tag, rest, amplitude, duty, speed, stride_hip, balance if len(legs) == 2 else None
                )
                hip, knee, ankle = rest[tag]
                print("    %-5s %-8s turns %+.0f..%+.0f degrees from its bound pose, length %.2f..%.2f" % (
                    clip, tag, np.degrees(thigh.min()), np.degrees(thigh.max()), slide.min(), slide.max()))
                track("thigh_" + tag, "rotation", Rotation.from_rotvec(np.outer(thigh, [1, 0, 0])).as_quat())
                track("shin_" + tag, "rotation", Rotation.from_rotvec(np.outer(shin, [1, 0, 0])).as_quat())
                track("foot_" + tag, "rotation", Rotation.from_rotvec(np.outer(foot, [1, 0, 0])).as_quat())
                track("shin_" + tag, "translation", np.outer(slide, knee - hip))
                track("foot_" + tag, "translation", np.outer(slide, ankle - knee))
        animations.append(dict(name=clip, samplers=samplers, channels=channels))
    if fly is not None:
        # Two keys: halfway open and the gliding pose (DinoRig.fly).
        samplers, channels = [], []
        still = accessor(np.array([0.0, 1.0]), "<f4", 5126, "SCALAR", True)
        middle, glide = fly
        for name, rotation in glide.items():
            keys = np.stack([middle[name].as_quat(), rotation.as_quat()])
            samplers.append(dict(input=still, output=accessor(keys, "<f4", 5126, "VEC4"), interpolation="LINEAR"))
            channels.append(dict(sampler=len(samplers) - 1, target=dict(node=names.index(name), path="rotation")))
        animations.append(dict(name="fly", samplers=samplers, channels=channels))
    uris = [dict(uri=f"{model}_{suffix}.png") for suffix, _ in slots]
    material = dict(
        name=model,
        doubleSided=mat.get("doubleSided", False),
        normalTexture=dict(index=1),
        pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicRoughnessTexture=dict(index=2)),
    )
    binary.extend(bytes(-len(binary) % 4))
    asset = dict(doc["asset"], generator="Dinosaur Park creature rig builder")
    if marks:
        asset["extras"] = marks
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
    if model in hock.LEGGY:
        hock.add(output / (model + ".glb"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rerig", action="store_true", help="bind the models in OUTPUT again")
    parser.add_argument("paths", nargs="+", help="SOURCE_DIR OUTPUT [names], or with --rerig OUTPUT [names]")
    args = parser.parse_args()
    if not args.rerig and len(args.paths) < 2:
        parser.error("expected SOURCE_DIR OUTPUT [names...]")
    paths = args.paths[:1] + args.paths if args.rerig else args.paths
    sources, output, only = Path(paths[0]), Path(paths[1]), paths[2:]
    unknown = sorted(set(only) - FILES.keys())
    if unknown:
        parser.error(f"unknown model keys: {', '.join(unknown)} (choose from {', '.join(FILES)})")
    output.mkdir(exist_ok=True, parents=True)
    for key, filename in FILES.items():
        if only and key not in only:
            continue
        write_model(key, sources / ((key if args.rerig else filename) + ".glb"), output, args.rerig)
