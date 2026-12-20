"""Give a crowd mesh the owner's skeleton for the near-camera crowd (item-195).

    uv run --with numpy --with scipy python tools/people/crowd.py TYPE... [OUT_DIR]

Writes people/rigged_<TYPE>.glb from people/<TYPE>.glb: the same mesh, texture, clothing
colors, hair and skin mask as the shader crowd, so a person looks the same when the
skeleton takes over near the camera (Matt, 2026-12-20: "their appearance has to be as
similar as possible before and after"). Only the skin is new.

The owner's skeleton (assets/standalone/owner/owner_park.glb) is fitted to the crowd
body: its bones keep their rotations and names, their lengths follow the crowd's own
joints (hip, knee, shoulder and elbow heights from the crowd's limb data, the head to the
top), so children get a child's legs. It is bound in the pose the crowd stands in (limbs along the crowd's), so
with no movement the skin is the identity. The game walks it with normative human gait
curves on the crowd's own phase and stride (src/presentation/animation/crowd_gait.zig):
the file carries no clips. Skin weights come from the owner's mesh posed the same way,
kept to the limbs the crowd's own limb data names.

The crowd's limb data (src/viewer/shaders/model.vert posePerson): second UV x = limb
(1, 3 = the person's left leg and arm at negative x, 2, 4 = right, 5 = head) plus a
quarter of its weight, second UV y = knee or elbow height (negative = hair), vertex alpha
= half the hip or shoulder height.
"""
import json
import struct
import sys
from pathlib import Path

import numpy as np
from scipy.spatial.transform import Rotation as R

sys.path.insert(0, str(Path(__file__).resolve().parent))
from owner import Rig, _weights, accessor, read_glb  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OWNER = ROOT / "assets/standalone/owner/owner_park.glb"
PEOPLE = ROOT / "assets/standalone/people"
FINGERS = ("thumb", "index", "middle", "ring", "pinky")


def crowd_mesh(type_id):
    doc, blob = read_glb(PEOPLE / ("%d.glb" % type_id))
    prim, = doc["meshes"][0]["primitives"]
    att = prim["attributes"]
    get = {k: accessor(doc, blob, i) for k, i in att.items()}
    tri = accessor(doc, blob, prim["indices"]).reshape(-1, 3)
    return doc, get, tri


def landmarks(v, uv2, color):
    """Joint heights and places of a crowd body from its limb data."""
    limb = np.floor(uv2[:, 0]).astype(int)
    weight = (uv2[:, 0] - limb) * 4
    legs = (limb == 1) | (limb == 2)
    arms = (limb == 3) | (limb == 4)
    out = dict(top=v[:, 1].max(),
               hip=np.median(color[legs, 3]) * 2, knee=np.median(uv2[legs, 1]),
               shoulder=np.median(color[arms, 3]) * 2, elbow=np.median(uv2[arms, 1]),
               neck=np.median(color[limb == 5, 3]) * 2)
    # Where each limb runs: the middle of its vertices at a height.
    for name, sel, side in (("leg_l", limb == 1, -1), ("leg_r", limb == 2, 1),
                            ("arm_l", limb == 3, -1), ("arm_r", limb == 4, 1)):
        part = v[sel & (weight > 0.2)]
        whole = v[sel]

        def at(y, part=part, whole=whole):
            for band in (0.03, 0.06, 0.12):
                for pts in (part, whole):
                    near = pts[np.abs(pts[:, 1] - y) < band]
                    if len(near) >= 4:
                        return np.median(near, 0)
            raise ValueError("no limb vertices near %.2f m" % y)
        out[name] = at
        out[name + "_low"] = part[:, 1].min()
    return out, limb, weight


def chain(rig, name):
    """Joint indices of `name` and everything under it."""
    start = rig.joints[rig.names.index(name)]
    found, todo = [], [start]
    kids = {}
    for c, p in rig.parent.items():
        kids.setdefault(p, []).append(c)
    while todo:
        i = todo.pop()
        found.append(i)
        todo.extend(kids.get(i, []))
    return found


def fit(rig, mark):
    """The owner's rest nodes with bone lengths for this body (rotations unchanged)."""
    nodes = json.loads(json.dumps(rig.nodes))
    index = {nd.get("name"): k for k, nd in enumerate(nodes)}
    world = {nm: rig.world(index[nm])[:3, 3] for nm in rig.names}

    def scale(name, k):
        t = nodes[index[name]].get("translation", [0, 0, 0])
        nodes[index[name]]["translation"] = [float(x) * k for x in t]

    def scale_y(name, k):
        t = list(nodes[index[name]].get("translation", [0, 0, 0]))
        nodes[index[name]]["translation"] = [float(t[0]), float(t[1]) * k, float(t[2])]

    hip_o, knee_o = world["thigh_l"][1], world["calf_l"][1]
    leg_k = mark["hip"] / hip_o
    scale("pelvis", leg_k)
    for side in "lr":
        scale("thigh_" + side, leg_k)
        scale("calf_" + side, (mark["hip"] - mark["knee"]) / (hip_o - knee_o))
        lower = (mark["knee"] - leg_k * world["foot_l"][1]) / (knee_o - world["foot_l"][1])
        scale("foot_" + side, lower)
        for nm in ("ball_", "ball_leaf_"):
            scale(nm + side, leg_k)
    # The trunk from the pelvis to the shoulders, then the neck, then the head to the top.
    pelvis_y = leg_k * world["pelvis"][1]
    torso_k = (mark["shoulder"] - pelvis_y) / (world["upperarm_l"][1] - world["pelvis"][1])
    for nm in ("spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r"):
        scale(nm, torso_k)
    scale_y("neck_01", max(mark["neck"] - (pelvis_y + torso_k * (world["spine_03"][1] - world["pelvis"][1])), 0.02)
            / (world["neck_01"][1] - world["spine_03"][1]))
    neck_y = mark["neck"]
    head_k = (mark["top"] - neck_y) / (rig.v[:, 1].max() - world["neck_01"][1])
    scale("Head", head_k)
    # Shoulders as wide as the crowd's: upper arms where the arm hangs below them.
    arm_x = np.mean([abs(mark[a](mark["shoulder"] - 0.10)[0]) for a in ("arm_l", "arm_r")])
    for side in "lr":
        scale("upperarm_" + side, max(arm_x - torso_k * abs(world["clavicle_l"][0]), 0.05)
              / abs(world["upperarm_l"][0] - world["clavicle_l"][0]))
        scale("lowerarm_" + side, (mark["shoulder"] - mark["elbow"]) / (world["lowerarm_l"][0] - world["upperarm_l"][0]))
        scale("hand_" + side, (mark["shoulder"] - mark["elbow"]) / (world["lowerarm_l"][0] - world["upperarm_l"][0]))
    for nm in rig.names:
        if nm.startswith(FINGERS):
            scale(nm, (mark["shoulder"] - mark["elbow"]) / (world["lowerarm_l"][0] - world["upperarm_l"][0]))
    return nodes, leg_k


def local(nd):
    m = np.eye(4)
    m[:3, :3] = R.from_quat(nd.get("rotation", [0, 0, 0, 1])).as_matrix() * np.array(nd.get("scale", [1, 1, 1]))
    m[:3, 3] = nd.get("translation", [0, 0, 0])
    return m


def globals_of(rig, nodes):
    out = {}

    def g(i):
        if i not in out:
            out[i] = (g(rig.parent[i]) if i in rig.parent else np.eye(4)) @ local(nodes[i])
        return out[i]
    for i in range(len(nodes)):
        g(i)
    return out


def bind(rig, nodes, mark):
    """World matrices of the fitted skeleton with its limbs along the crowd's limbs."""
    G = globals_of(rig, nodes)
    index = {nd.get("name"): k for k, nd in enumerate(nodes)}

    def aim(bone, child, target):
        i, c = index[bone], index[child]
        p = G[i][:3, 3]
        now = G[c][:3, 3] - p
        want = target - p
        axis = np.cross(now, want)
        s = np.linalg.norm(axis)
        if s < 1e-8 or target is None:
            return
        q = R.from_rotvec(axis / s * np.arctan2(s, np.dot(now, want))).as_matrix()
        x = np.eye(4)
        x[:3, :3] = q
        x[:3, 3] = p - q @ p
        for j in chain(rig, bone):
            G[j] = x @ G[j]

    def over(bone, target):
        # The owner's shoulders and hips sit where his own body has them front to back. A
        # crowd body with a pack or a belly has its limbs elsewhere, and a joint 15 cm behind
        # its limb swings the limb about the wrong point (and takes the wrong skin).
        shift = target[2] - G[index[bone]][2, 3]
        for j in chain(rig, bone):
            G[j][2, 3] += shift

    # Crowd left (negative x) is the owner's right.
    for side, arm, leg in (("r", "arm_l", "leg_l"), ("l", "arm_r", "leg_r")):
        over("thigh_" + side, mark[leg](mark["knee"]))
        over("upperarm_" + side, mark[arm](mark["elbow"]))
        aim("thigh_" + side, "calf_" + side, mark[leg](mark["knee"]))
        aim("calf_" + side, "foot_" + side, mark[leg](0.12))
        aim("upperarm_" + side, "lowerarm_" + side, mark[arm](mark["elbow"]))
        aim("lowerarm_" + side, "hand_" + side, mark[arm](mark[arm + "_low"] + 0.13))
    return G


def build(type_id, out_dir=PEOPLE):
    type_id = int(type_id)
    stem = "rigged_%d" % type_id
    rig = Rig(OWNER)
    doc, att, tri = crowd_mesh(type_id)
    v, n = att["POSITION"], att["NORMAL"]
    mark, limb, weight = landmarks(v, att["TEXCOORD_1"], att["COLOR_0"])
    nodes, leg_k = fit(rig, mark)
    G = bind(rig, nodes, mark)

    # The owner's mesh posed as this body stands, for the weights.
    ibm = accessor(rig.doc, rig.blob, rig.doc["skins"][0]["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
    skin = np.stack([G[j] @ ibm[k] for k, j in enumerate(rig.joints)])
    m = np.einsum("vj,jab->vab", rig.w, skin)
    posed_v = np.einsum("vab,vb->va", m[:, :3, :3], rig.v) + m[:, :3, 3]
    posed_n = np.einsum("vab,vb->va", m[:, :3, :3], rig.n)
    posed_n /= np.maximum(np.linalg.norm(posed_n, axis=1, keepdims=True), 1e-9)

    class Body:
        pass
    body = Body()
    body.v, body.n, body.w, body.names = posed_v, posed_n, rig.w, rig.names

    # Weld seams so both sides of a UV seam move together.
    _, first, group = np.unique(np.round(v / 1e-5).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    group = group.ravel()
    wn = np.zeros((len(first), 3))
    np.add.at(wn, group, n)
    wn /= np.maximum(np.linalg.norm(wn, axis=1, keepdims=True), 1e-9)
    joints, weights = _weights(v[first], wn, group[tri], body)
    joints, weights = joints[group], weights[group]

    # Keep each crowd limb on its own bones, as the crowd's shader moves it.
    sides = {"l": 2, "r": 1}
    arm_of = {s: set(chain(rig, "upperarm_" + s)) for s in "lr"}
    leg_of = {s: set(chain(rig, "thigh_" + s)) for s in "lr"}
    joint_id = np.array(rig.joints)
    full = np.zeros((len(v), len(rig.joints)), np.float32)
    for k in range(4):
        np.add.at(full, (np.arange(len(v)), joints[:, k]), weights[:, k])
    arm_cols = {s: np.isin(joint_id, list(arm_of[s])) for s in "lr"}
    leg_cols = {s: np.isin(joint_id, list(leg_of[s])) for s in "lr"}
    any_arm = arm_cols["l"] | arm_cols["r"]
    any_leg = leg_cols["l"] | leg_cols["r"]
    for s, crowd_leg in sides.items():
        crowd_arm = crowd_leg + 2
        on_arm = (limb == crowd_arm) & (weight > 0.99)
        full[np.ix_(on_arm, ~arm_cols[s])] = 0
        on_leg = (limb == crowd_leg) & (weight > 0.99)
        full[np.ix_(on_leg, ~leg_cols[s])] = 0
    # Arms by their bones' segments: the owner's posed hand does not always reach the
    # crowd's, and the nearest owner vertices there can be his hip.
    index = {nd.get("name"): k for k, nd in enumerate(nodes)}
    for s, crowd_leg in sides.items():
        sel = (limb == crowd_leg + 2) & (weight > 0.99)
        bones = ["upperarm_" + s, "lowerarm_" + s, "hand_" + s]
        pts = [G[index[nm]][:3, 3] for nm in bones]
        pts.append(pts[2] + 0.4 * (pts[2] - pts[1]))
        dist = []
        for k in range(3):
            seg = pts[k + 1] - pts[k]
            t = np.clip(((v[sel] - pts[k]) @ seg) / (seg @ seg), 0, 1)
            dist.append(np.linalg.norm(v[sel] - (pts[k] + t[:, None] * seg), axis=1))
        dist = np.stack(dist, 1)
        near = np.exp(-(dist - dist.min(1, keepdims=True)) / 0.015)
        near /= near.sum(1, keepdims=True)
        full[sel] = 0
        for k, nm in enumerate(bones):
            full[sel, rig.names.index(nm)] = near[:, k]
    trunk = (limb == 0) | (limb == 5)
    full[np.ix_(trunk, any_arm | any_leg)] = 0
    legs = (limb == 1) | (limb == 2)
    full[np.ix_(legs, any_arm)] = 0
    arms = (limb == 3) | (limb == 4)
    full[np.ix_(arms, any_leg)] = 0
    empty = full.sum(1) < 1e-6
    if empty.any():
        # Fall back to the nearest joint of the vertex's own kind.
        full[np.ix_(empty, [rig.names.index("spine_02")])] = 1
    full /= full.sum(1, keepdims=True)
    top = np.argsort(-full, 1)[:, :4]
    tw = np.take_along_axis(full, top, 1)
    tw[tw < 0.02] = 0
    tw /= tw.sum(1, keepdims=True)
    joints, weights = top.astype(np.uint16), tw.astype(np.float32)

    # The crowd file with the skin added. Images and masks stay the crowd's own.
    src, blob = read_glb(PEOPLE / ("%d.glb" % type_id))
    binary = bytearray(blob)
    out = json.loads(json.dumps(src))

    def add(data, dtype, component, shape):
        arr = np.ascontiguousarray(data, dtype=dtype)
        binary.extend(bytes(-len(binary) % 4))
        out["bufferViews"].append(dict(buffer=0, byteOffset=len(binary), byteLength=arr.nbytes))
        binary.extend(arr.tobytes())
        out["accessors"].append(dict(bufferView=len(out["bufferViews"]) - 1, componentType=component,
                                     count=len(arr), type=shape))
        return len(out["accessors"]) - 1

    prim = out["meshes"][0]["primitives"][0]
    prim["attributes"]["JOINTS_0"] = add(joints, "<u2", 5123, "VEC4")
    prim["attributes"]["WEIGHTS_0"] = add(weights, "<f4", 5126, "VEC4")
    inverse = np.stack([np.linalg.inv(G[j]) for j in rig.joints]).transpose(0, 2, 1).reshape(-1, 16)
    skin_doc = dict(rig.doc["skins"][0])
    skin_doc["inverseBindMatrices"] = add(inverse, "<f4", 5126, "MAT4")
    skel = json.loads(json.dumps(nodes))
    skel[rig.mesh_node] = dict(name=stem, mesh=0, skin=0)
    out["nodes"] = skel
    out["skins"] = [skin_doc]
    out["meshes"][0]["name"] = stem
    roots = [i for i in range(len(skel)) if i not in {c for nd in skel for c in nd.get("children", [])}]
    out["scenes"] = [dict(nodes=roots)]
    out["scene"] = 0
    # The crowd's own texture and masks (sibling files, shared in the pack).
    out["materials"][0]["name"] = stem
    out.setdefault("asset", {}).setdefault("extras", {})["credits"] = (
        "Skeleton: Universal Animation Library 1 and 2 by Quaternius, CC0, fitted to the crowd mesh")
    out["asset"]["generator"] = "Dinosaur Park tools/people/crowd.py"
    binary.extend(bytes(-len(binary) % 4))
    out["buffers"] = [dict(byteLength=len(binary))]
    text = json.dumps(out, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path = Path(out_dir) / (stem + ".glb")
    path.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(binary), len(text), b"JSON")
                     + text + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    print("%s: %d vertices, legs x%.2f, hip %.2f knee %.2f shoulder %.2f elbow %.2f top %.2f, %.0f KB" % (
        path, len(v), leg_k, mark["hip"], mark["knee"], mark["shoulder"], mark["elbow"], mark["top"],
        path.stat().st_size / 1e3))
    return path


if __name__ == "__main__":
    args = sys.argv[1:]
    out_dir = PEOPLE
    if args and not args[-1].isdigit():
        out_dir = Path(args.pop())
    for t in args:
        build(t, out_dir)
