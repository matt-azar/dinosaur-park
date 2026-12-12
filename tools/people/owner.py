"""Bind the owner's fal model to the animation library's skeleton (survival mode).

    MESHOPT_LIBRARY=... uv run --with numpy --with scipy --with pillow \
        python tools/people/owner.py STAGE/owner.glb UAL1_Standard.glb UAL2_Standard.glb assets/people/owner.glb

The owner (tools/environment/generate.py, HUMANS) comes from fal standing in a T pose like
Quaternius's mannequin in the Universal Animation Library (CC0, assets/people/CREDITS.md).
So he needs no retargeting: his mesh is reduced, scaled to the mannequin's height, warped
part by part onto the mannequin's shape only to look up its skin weights (the nearest
mannequin vertices on the same side of the body, then smoothed over his own surface), and
written with the mannequin's own skeleton and the clips the game uses from both packs, plus
clips made here for what the packs lack (lying prone, crawling, a rifle held at the
shoulder). Every clip is the library's or ours: the GLB is CC0 plus our own work.
"""
import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
from scipy.spatial.transform import Rotation as R

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "environment"))
from simplify import simplify

TRIANGLES = 18000
TEXTURE = 1024
# Clips taken from the packs: game name -> (pack, clip). Loops end in _loop.
CLIPS = {
    "idle_loop": (1, "Idle_Loop"),
    "walk_loop": (1, "Walk_Loop"),
    "jog_loop": (1, "Jog_Fwd_Loop"),
    "sprint_loop": (1, "Sprint_Loop"),
    "crouch_idle_loop": (1, "Crouch_Idle_Loop"),
    "crouch_walk_loop": (1, "Crouch_Fwd_Loop"),
    "swim_loop": (1, "Swim_Fwd_Loop"),
    "tread_loop": (1, "Swim_Idle_Loop"),
    "torch_loop": (1, "Idle_Torch_Loop"),
    "aim_up": (1, "Pistol_Aim_Up"),
    "aim_level": (1, "Pistol_Aim_Neutral"),
    "aim_down": (1, "Pistol_Aim_Down"),
    "shoot": (1, "Pistol_Shoot"),
    "reload": (1, "Pistol_Reload"),
    "interact": (1, "Interact"),
    "pick_up": (1, "PickUp_Table"),
    "hit": (1, "Hit_Chest"),
    "death": (1, "Death01"),
    "sit_loop": (1, "Sitting_Idle_Loop"),
    "kneel_loop": (1, "Fixing_Kneeling"),
    "chop_loop": (2, "TreeChopping_Loop"),
    "eat": (2, "Consume"),
    "get_up": (2, "LayToIdle"),
    "carry_loop": (2, "Walk_Carry_Loop"),
}


def read_glb(path):
    raw = Path(path).read_bytes()
    n = struct.unpack("<I", raw[12:16])[0]
    doc = json.loads(raw[20:20 + n])
    return doc, raw[20 + n + 8:]


def accessor(doc, blob, i):
    a = doc["accessors"][i]
    view = doc["bufferViews"][a["bufferView"]]
    kind = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[a["componentType"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
    start = view.get("byteOffset", 0) + a.get("byteOffset", 0)
    stride = view.get("byteStride", 0)
    item = np.dtype(kind).itemsize * width
    if stride and stride != item:
        rows = np.frombuffer(blob, np.uint8, a["count"] * stride, start).reshape(-1, stride)[:, :item]
        out = np.frombuffer(rows.tobytes(), kind).reshape(a["count"], width)
    else:
        out = np.frombuffer(blob, kind, a["count"] * width, start).reshape(a["count"], width)
    if a.get("normalized") and kind != np.float32:
        out = out / np.iinfo(kind).max
    return out.astype(np.float32 if kind == np.float32 or a.get("normalized") else np.int64)


def owner_mesh(path):
    doc, blob = read_glb(path)
    prim = doc["meshes"][0]["primitives"][0]
    att = prim["attributes"]
    v = accessor(doc, blob, att["POSITION"])
    n = accessor(doc, blob, att["NORMAL"])
    uv = accessor(doc, blob, att["TEXCOORD_0"])
    tri = accessor(doc, blob, prim["indices"]).reshape(-1, 3)
    node = doc["nodes"][doc["scenes"][0]["nodes"][0]]
    while "mesh" not in node:
        node = doc["nodes"][node["children"][0]]
    if "rotation" in node or "matrix" in node or "scale" in node:
        m = np.eye(3)
        if "rotation" in node:
            m = R.from_quat(node["rotation"]).as_matrix()
        if "scale" in node:
            m = m * np.array(node["scale"])
        v, n = v @ m.T, n @ m.T
    images = []
    for im in doc["images"]:
        view = doc["bufferViews"][im["bufferView"]]
        images.append(blob[view.get("byteOffset", 0):view.get("byteOffset", 0) + view["byteLength"]])
    mat = doc["materials"][prim.get("material", 0)]
    pics = {}
    for key, ref in (("color", mat["pbrMetallicRoughness"].get("baseColorTexture")),
                     ("normal", mat.get("normalTexture")),
                     ("orm", mat["pbrMetallicRoughness"].get("metallicRoughnessTexture"))):
        if ref is not None:
            pics[key] = images[doc["textures"][ref["index"]]["source"]]
    return v, n, uv, tri, pics


class Rig:
    """The mannequin's skeleton, mesh and skin from one pack."""

    def __init__(self, path):
        self.doc, self.blob = read_glb(path)
        d = self.doc
        self.nodes = d["nodes"]
        self.parent = {}
        for i, nd in enumerate(self.nodes):
            for c in nd.get("children", []):
                self.parent[c] = i
        skin = d["skins"][0]
        self.joints = skin["joints"]
        self.names = [self.nodes[j]["name"] for j in self.joints]
        mesh_node = next(i for i, nd in enumerate(self.nodes) if "mesh" in nd)
        self.mesh_node = mesh_node
        prim = d["meshes"][self.nodes[mesh_node]["mesh"]]["primitives"]
        vs, ns, js, ws = [], [], [], []
        for p in prim:
            a = p["attributes"]
            vs.append(accessor(d, self.blob, a["POSITION"]))
            ns.append(accessor(d, self.blob, a["NORMAL"]))
            js.append(accessor(d, self.blob, a["JOINTS_0"]))
            ws.append(accessor(d, self.blob, a["WEIGHTS_0"]))
        self.v, self.n = np.concatenate(vs), np.concatenate(ns)
        joints, weights = np.concatenate(js), np.concatenate(ws)
        self.w = np.zeros((len(self.v), len(self.joints)), np.float32)
        for k in range(4):
            np.add.at(self.w, (np.arange(len(self.v)), joints[:, k]), weights[:, k])
        self.w /= self.w.sum(1, keepdims=True)

    def local(self, i):
        nd = self.nodes[i]
        m = np.eye(4)
        m[:3, :3] = R.from_quat(nd.get("rotation", [0, 0, 0, 1])).as_matrix() * np.array(nd.get("scale", [1, 1, 1]))
        m[:3, 3] = nd.get("translation", [0, 0, 0])
        return m

    def world(self, i):
        m = self.local(i)
        while i in self.parent:
            i = self.parent[i]
            m = self.local(i) @ m
        return m

    def at(self, name):
        i = next(k for k, nd in enumerate(self.nodes) if nd.get("name") == name)
        return self.world(i)[:3, 3]


def warp(v, rig):
    """Move the owner's vertices onto the mannequin's proportions: height by knots, arms by span."""
    top_m = rig.v[:, 1].max()
    arm_m = rig.at("upperarm_l")[1]
    hip_m = rig.at("thigh_l")[1]
    knee_m = rig.at("calf_l")[1]
    tip_m = rig.v[:, 0].max()
    sh_m = rig.at("upperarm_l")[0]
    top = v[:, 1].max()
    # His arms: the vertices beyond the chest's width at shoulder height.
    body = v[np.abs(v[:, 1] - 0.4 * top) < 0.05 * top]
    chest = np.percentile(np.abs(body[:, 0]), 98)
    arms = v[np.abs(v[:, 0]) > chest * 1.6]
    arm = np.median(arms[:, 1])
    tip = np.abs(v[:, 0]).max()
    knots_o = np.array([0, arm * hip_m / arm_m * 0.98, arm, top])
    knots_m = np.array([0, hip_m, arm_m, top_m])
    out = v.copy()
    out[:, 1] = np.interp(v[:, 1], knots_o, knots_m)
    sh = sh_m * chest / max(np.abs(rig.v[np.abs(rig.v[:, 1] - 1.2) < 0.06][:, 0]).max(), 1e-3) * 1.0
    ax = np.abs(v[:, 0])
    far = ax > sh
    scale_arm = (tip_m - sh_m) / max(tip - sh, 1e-3)
    out[far, 0] = np.sign(v[far, 0]) * (sh_m + (ax[far] - sh) * scale_arm)
    out[~far, 0] = v[~far, 0] * sh_m / sh
    print("  his arm line %.3f m, tips %.3f, chest %.3f; knee %.2f" % (arm, tip, chest, knee_m))
    return out


def adjacency(tri, count):
    rows = np.concatenate([tri[:, 0], tri[:, 1], tri[:, 2], tri[:, 1], tri[:, 2], tri[:, 0]])
    cols = np.concatenate([tri[:, 1], tri[:, 2], tri[:, 0], tri[:, 0], tri[:, 1], tri[:, 2]])
    from scipy.sparse import coo_matrix
    a = coo_matrix((np.ones(len(rows), np.float32), (rows, cols)), shape=(count, count)).tocsr()
    a.data[:] = 1
    deg = np.asarray(a.sum(1)).ravel()
    deg[deg == 0] = 1
    return a, deg


def weights_for(v, n, tri, rig):
    """Skin weights from the mannequin, worked out once per place on his surface.

    Vertices split along UV seams share a place: they must get the same weights, or the
    seams open into cracks as he moves."""
    _, first, group = np.unique(np.round(v / 1e-5).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    group = group.ravel()
    normals = np.zeros((len(first), 3))
    np.add.at(normals, group, n)
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
    joints, weights = _weights(v[first], normals, group[tri], rig)
    return joints[group], weights[group]


def _weights(v, n, tri, rig):
    tree = cKDTree(rig.v)
    dist, near = tree.query(v, k=8)
    left = np.array([nm.endswith("_l") for nm in rig.names])
    right = np.array([nm.endswith("_r") for nm in rig.names])
    w = np.zeros((len(v), len(rig.names)), np.float32)
    agree = (rig.n[near] * n[:, None, :]).sum(2)
    k = 1.0 / (dist + 0.01) * np.clip(agree + 0.6, 0.05, 1.6)
    for j in range(near.shape[1]):
        w += rig.w[near[:, j]] * k[:, j:j + 1]
    side = v[:, 0]
    w[np.ix_(side < -0.015, left)] = 0
    w[np.ix_(side > 0.015, right)] = 0
    w /= np.maximum(w.sum(1, keepdims=True), 1e-6)
    a, deg = adjacency(tri, len(v))
    for _ in range(6):
        w = 0.5 * w + 0.5 * (a @ w) / deg[:, None]
        w[np.ix_(side < -0.015, left)] = 0
        w[np.ix_(side > 0.015, right)] = 0
        w /= np.maximum(w.sum(1, keepdims=True), 1e-6)
    top = np.argsort(-w, 1)[:, :4]
    tw = np.take_along_axis(w, top, 1)
    tw[tw < 0.02] = 0
    tw /= tw.sum(1, keepdims=True)
    return top.astype(np.uint16), tw.astype(np.float32)


def picture(data, mode, size, jpeg, uv=None, tri=None):
    im = Image.open(io.BytesIO(data)).convert(mode)
    if uv is not None:
        # Texels no triangle uses take the nearest used one, so the smaller picture and its
        # mipmaps do not pull the white background in along the seams.
        from PIL import ImageDraw
        from scipy.ndimage import distance_transform_edt
        w, h = im.size
        mask = Image.new("L", (w, h), 0)
        draw = ImageDraw.Draw(mask)
        px = uv * np.array([w, h])
        for a, b, c in tri:
            draw.polygon([tuple(px[a]), tuple(px[b]), tuple(px[c])], fill=255, outline=255)
        covered = np.asarray(mask) > 0
        near = distance_transform_edt(~covered, return_distances=False, return_indices=True)
        arr = np.asarray(im)
        im = Image.fromarray(arr[near[0], near[1]])
    im = im.resize((size, size), Image.LANCZOS)
    out = io.BytesIO()
    if jpeg:
        im.save(out, "JPEG", quality=88)
        return out.getvalue(), "image/jpeg"
    im.save(out, "PNG", optimize=True)
    return out.getvalue(), "image/png"


# --- clips made here ----------------------------------------------------------------------
class Poser:
    """World-space posing on the rest skeleton.

    A spec per bone is a scipy Rotation (turned about world axes on top of where its parent
    put it), a direction (np.array: the bone's own axis, local +Y, is swung onto it), or a
    function (posed, w) -> one of those, called with the bones posed so far and the bone's
    own world matrix before turning: two-bone reaches are worked out that way."""

    def __init__(self, rig):
        self.rig = rig
        self.index = {nd.get("name"): k for k, nd in enumerate(rig.nodes)}
        self.order = sorted(rig.names, key=lambda nm: self._depth(self.index[nm]))
        self.rest = {nm: rig.world(self.index[nm]) for nm in rig.names}

    def _depth(self, i):
        d = 0
        while i in self.rig.parent:
            i = self.rig.parent[i]
            d += 1
        return d

    def pose(self, specs, move=(0.0, 0.0, 0.0)):
        rig = self.rig
        posed, out = {}, {}
        for nm in self.order:
            i = self.index[nm]
            p = rig.parent.get(i)
            pname = rig.nodes[p].get("name") if p is not None else None
            parent_w = posed[pname] if pname in posed else (rig.world(p) if p is not None else np.eye(4))
            w = parent_w @ rig.local(i)
            spec = specs.get(nm)
            if callable(spec):
                spec = spec(posed, w)
            if isinstance(spec, np.ndarray):
                axis = w[:3, :3] @ np.array([0.0, 1.0, 0.0])
                spec = swing(axis, spec)
            if spec is not None:
                w = w.copy()
                w[:3, :3] = spec.as_matrix() @ w[:3, :3]
            if nm == "pelvis":
                w = w.copy()
                w[:3, 3] = w[:3, 3] + np.array(move)
            posed[nm] = w
            local = np.linalg.inv(parent_w) @ w
            basis = local[:3, :3] / np.linalg.norm(local[:3, :3], axis=0)
            out[nm] = (R.from_matrix(basis).as_quat(), local[:3, 3])
        self.last = posed
        return out


def swing(a, b):
    a = a / np.linalg.norm(a)
    b = b / np.linalg.norm(b)
    c = np.cross(a, b)
    s = np.linalg.norm(c)
    if s < 1e-8:
        return R.identity()
    return R.from_rotvec(c / s * np.arctan2(s, np.dot(a, b)))


def ax(axis, deg):
    return R.from_rotvec(np.array(axis, float) * np.radians(deg))


def unit(*v):
    v = np.array(v, float)
    return v / np.linalg.norm(v)


def elbow(shoulder, target, upper, fore, pole):
    """Where the elbow goes for a hand at target (two bones, bending toward pole)."""
    d = target - shoulder
    dist = min(np.linalg.norm(d), (upper + fore) * 0.999)
    d = d / np.linalg.norm(d)
    a = (upper ** 2 - fore ** 2 + dist ** 2) / (2 * dist)
    h = np.sqrt(max(upper ** 2 - a ** 2, 0.0))
    bend = pole - np.dot(pole, d) * d
    bend = bend / max(np.linalg.norm(bend), 1e-6)
    return shoulder + d * a + bend * h


# The rifle, in the standing rest frame (front is +Z, his left is +X): its butt at the right
# shoulder, the right hand at the grip, the left under the fore-end, the sights under his
# right eye. The game attaches the rifle to spine_03 with the same points (Owner.RIFLE_*).
GRIP = np.array([-0.11, 1.46, 0.20])
FORE = np.array([-0.06, 1.46, 0.50])


GRIP_PRONE = [-0.10, 0.27, 0.44]   # lying down, in the model's own space (the ground at 0)
FORE_PRONE = [-0.03, 0.25, 0.64]


class Reach:
    """The hands on the rifle, held in the chest's frame: specs for one arm."""

    def __init__(self, poser, side, point, pole, fixed=False):
        rig = poser.rig
        self.p, self.side, self.point, self.pole = poser, side, point, np.array(pole, float)
        self.fixed = fixed   # the point is in the model's own space (lying down), not the chest's
        self.upper = np.linalg.norm(rig.at("lowerarm_" + side) - rig.at("upperarm_" + side))
        self.fore = np.linalg.norm(rig.at("hand_" + side) - rig.at("lowerarm_" + side))
        self.chest_rest = poser.rest["spine_03"]

    def target(self, posed):
        if self.fixed:
            return np.array(self.point, float)
        local = np.linalg.inv(self.chest_rest) @ np.append(self.point, 1.0)
        return (posed["spine_03"] @ local)[:3]

    def specs(self):
        def up(posed, w):
            t = self.target(posed)
            pole = self.pole if self.fixed else posed["spine_03"][:3, :3] @ self.pole
            e = elbow(w[:3, 3], t, self.upper, self.fore, pole)
            return e - w[:3, 3]

        def low(posed, w):
            return self.target(posed) - w[:3, 3]

        def hand(posed, w):
            return (posed["lowerarm_" + self.side][:3, :3] @ np.array([0.0, 1.0, 0.0]))
        return {"upperarm_" + self.side: up, "lowerarm_" + self.side: low, "hand_" + self.side: hand}


def rifle_specs(poser, breath=0.0):
    specs = {}
    specs["spine_02"] = ax([1, 0, 0], 1.5 * breath)
    specs["neck_01"] = ax([0, 1, 0], -6) * ax([1, 0, 0], 6)
    specs["Head"] = ax([0, 0, 1], -10) * ax([1, 0, 0], 8)   # cheek down onto the stock
    specs.update(Reach(poser, "r", GRIP, [-0.6, -1.0, -0.3]).specs())
    specs.update(Reach(poser, "l", FORE, [0.5, -1.0, 0.0]).specs())
    return specs


def prone_specs(poser, phase, crawl):
    """Lying on his belly, head to +Z, the rifle forward in both hands. phase 0..1 of a crawl."""
    s = np.sin(phase * 2 * np.pi) * crawl
    c = np.cos(phase * 2 * np.pi) * crawl
    specs = {}
    specs["pelvis"] = ax([0, 1, 0], 5 * c) * ax([1, 0, 0], 86)   # laid flat, hips rolling with the crawl
    specs["spine_02"] = ax([1, 0, 0], -8)
    specs["spine_03"] = ax([1, 0, 0], -16)                       # up on the elbows
    specs["neck_01"] = ax([1, 0, 0], -34)                        # looking ahead
    specs["Head"] = ax([1, 0, 0], -14)
    # The rifle level at the eye, the butt in the right shoulder, the elbows down on the ground.
    specs.update(Reach(poser, "r", GRIP_PRONE, [-0.5, -1.0, 0.0], True).specs())
    specs.update(Reach(poser, "l", FORE_PRONE, [0.5, -1.0, 0.0], True).specs())
    a, b = max(s, 0.0), max(-s, 0.0)
    specs["thigh_l"] = unit(0.18 + 0.55 * a, -0.05, -1.0 + 0.45 * a)
    specs["thigh_r"] = unit(-0.18 - 0.55 * b, -0.05, -1.0 + 0.45 * b)
    specs["calf_l"] = unit(0.12 + 0.1 * a, 0.0, -1.0)
    specs["calf_r"] = unit(-0.12 - 0.1 * b, 0.0, -1.0)
    specs["foot_l"] = unit(0.05, -0.9, -0.45)
    specs["foot_r"] = unit(-0.05, -0.9, -0.45)
    return specs


UPPER = {"spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "clavicle_r", "upperarm_l",
         "upperarm_r", "lowerarm_l", "lowerarm_r", "hand_l", "hand_r"}


def made_clips(rig):
    poser = Poser(rig)
    clips = {}
    pelvis = rig.at("pelvis")
    down = (0.0, 0.2 - pelvis[1], -0.25)

    def lying(specs):
        f = poser.pose(specs, down)
        # Set him on the ground: the lowest point of his chest and hips at belly height.
        return f
    clips["crawl_loop"] = (np.linspace(0, 1.6, 25), [lying(prone_specs(poser, k / 24, 1.0)) for k in range(25)], None)
    clips["prone_loop"] = (np.linspace(0, 4.0, 9), [lying(prone_specs(poser, 0.0, 0.0)) for k in range(9)], None)
    clips["rifle_loop"] = (np.linspace(0, 3.0, 13), [poser.pose(rifle_specs(poser, np.sin(k / 12 * 2 * np.pi)))
                                                     for k in range(13)], UPPER)
    return clips


def build(owner_path, pack1, pack2, out_path):
    rig1, rig2 = Rig(pack1), Rig(pack2)
    assert [n.get("name") for n in rig1.nodes] == [n.get("name") for n in rig2.nodes], "the packs' skeletons differ"
    v, n, uv, tri, pics = owner_mesh(owner_path)
    tri = simplify(v, n, uv, tri, TRIANGLES, True)   # keep the UV seams whole
    used, inverse = np.unique(tri, return_inverse=True)
    tri = inverse.reshape(-1, 3)
    v, n, uv = v[used], n[used], uv[used]
    v[:, 1] -= v[:, 1].min()
    v[:, 0] -= (v[:, 0].min() + v[:, 0].max()) / 2
    v[:, 2] -= np.median(v[v[:, 1] < 0.05 * v[:, 1].max()][:, 2]) - np.median(rig1.v[rig1.v[:, 1] < 0.1][:, 2])
    v *= rig1.v[:, 1].max() / v[:, 1].max()
    print("owner: %d triangles, %d vertices, %.2f m tall" % (len(tri), len(v), v[:, 1].max()))
    joints, weights = weights_for(warp(v, rig1), n, tri, rig1)

    binary = bytearray()
    views, accessors = [], []

    def add(data, dtype, component, shape, bounds=False, target=None):
        a = np.ascontiguousarray(data, dtype=dtype)
        binary.extend(bytes(-len(binary) % 4))
        view = dict(buffer=0, byteOffset=len(binary), byteLength=a.nbytes)
        if target:
            view["target"] = target
        views.append(view)
        binary.extend(a.tobytes())
        item = dict(bufferView=len(views) - 1, componentType=component, count=len(a), type=shape)
        if bounds:
            item.update(min=np.atleast_2d(a).min(0).tolist() if a.ndim > 1 else [float(a.min())],
                        max=np.atleast_2d(a).max(0).tolist() if a.ndim > 1 else [float(a.max())])
        accessors.append(item)
        return len(accessors) - 1

    attrs = dict(POSITION=add(v, "<f4", 5126, "VEC3", True), NORMAL=add(n, "<f4", 5126, "VEC3"),
                 TEXCOORD_0=add(uv, "<f4", 5126, "VEC2"), JOINTS_0=add(joints, "<u2", 5123, "VEC4"),
                 WEIGHTS_0=add(weights, "<f4", 5126, "VEC4"))
    prim = dict(attributes=attrs, indices=add(tri.ravel(), "<u2" if len(v) < 65536 else "<u4",
                                               5123 if len(v) < 65536 else 5125, "SCALAR"), material=0)
    images, textures = [], []

    def add_pic(key, mode, jpeg):
        data, mime = picture(pics[key], mode, TEXTURE, jpeg, uv, tri)
        binary.extend(bytes(-len(binary) % 4))
        views.append(dict(buffer=0, byteOffset=len(binary), byteLength=len(data)))
        binary.extend(data)
        images.append(dict(bufferView=len(views) - 1, mimeType=mime))
        textures.append(dict(source=len(images) - 1))
        return len(textures) - 1

    material = dict(name="owner", pbrMetallicRoughness=dict(baseColorTexture=dict(index=add_pic("color", "RGB", True)),
                    metallicFactor=0.0, roughnessFactor=1.0))
    if "normal" in pics:
        material["normalTexture"] = dict(index=add_pic("normal", "RGB", False))
    if "orm" in pics:
        material["pbrMetallicRoughness"]["metallicRoughnessTexture"] = dict(index=add_pic("orm", "RGB", True))
        material["pbrMetallicRoughness"]["metallicFactor"] = 1.0

    # Skeleton: the pack's nodes without its mesh node; ours takes its place.
    nodes = json.loads(json.dumps(rig1.nodes))
    old_mesh = rig1.mesh_node
    nodes[old_mesh] = dict(name="Owner", mesh=0, skin=0)
    skin = dict(rig1.doc["skins"][0])
    ibm = accessor(rig1.doc, rig1.blob, skin["inverseBindMatrices"])
    skin["inverseBindMatrices"] = add(ibm, "<f4", 5126, "MAT4")

    animations = []
    names = {i: nd.get("name") for i, nd in enumerate(nodes)}
    by_name = {nd.get("name"): i for i, nd in enumerate(nodes)}
    packs = {1: rig1, 2: rig2}
    for game, (pack, clip) in CLIPS.items():
        rig = packs[pack]
        anim = next(a for a in rig.doc["animations"] if a["name"] == clip)
        channels, samplers = [], []
        for ch in anim["channels"]:
            path = ch["target"]["path"]
            node = ch["target"]["node"]
            if path == "scale" or names.get(node) not in by_name:
                continue
            if path == "translation" and names[node] not in ("pelvis", "root"):
                continue   # bone lengths stay the mannequin's (the same here, and safer)
            s = anim["samplers"][ch["sampler"]]
            t = accessor(rig.doc, rig.blob, s["input"]).ravel()
            val = accessor(rig.doc, rig.blob, s["output"])
            samplers.append(dict(input=add(t, "<f4", 5126, "SCALAR", True), output=add(val, "<f4", 5126,
                            "VEC4" if path == "rotation" else "VEC3"), interpolation=s.get("interpolation", "LINEAR")))
            channels.append(dict(sampler=len(samplers) - 1, target=dict(node=by_name[names[node]], path=path)))
        animations.append(dict(name=game, channels=channels, samplers=samplers))
        print("  clip %-18s from %-22s %.2f s" % (game, clip, max(accessors[s["input"]]["max"][0] for s in samplers)))
    for game, (times, frames, only) in made_clips(rig1).items():
        channels, samplers = [], []
        tin = add(times.astype(np.float32), "<f4", 5126, "SCALAR", True)
        for nm in frames[0]:
            if only is not None and nm not in only:
                continue
            q = np.array([f[nm][0] for f in frames], np.float32)
            for k in range(1, len(q)):   # keep neighbors on the same hemisphere
                if np.dot(q[k], q[k - 1]) < 0:
                    q[k] = -q[k]
            samplers.append(dict(input=tin, output=add(q, "<f4", 5126, "VEC4"), interpolation="LINEAR"))
            channels.append(dict(sampler=len(samplers) - 1, target=dict(node=by_name[nm], path="rotation")))
            if nm == "pelvis":
                p = np.array([f[nm][1] for f in frames], np.float32)
                samplers.append(dict(input=tin, output=add(p, "<f4", 5126, "VEC3"), interpolation="LINEAR"))
                channels.append(dict(sampler=len(samplers) - 1, target=dict(node=by_name[nm], path="translation")))
        animations.append(dict(name=game, channels=channels, samplers=samplers))
        print("  clip %-18s made here, %.2f s" % (game, times[-1]))

    binary.extend(bytes(-len(binary) % 4))
    scene_nodes = [i for i in range(len(nodes)) if i not in {c for nd in nodes for c in nd.get("children", [])}]
    gltf = dict(asset=dict(version="2.0", generator="Dinosaur Park tools/people/owner.py",
                           extras=dict(credits="Skeleton and clips: Universal Animation Library 1 and 2 by Quaternius, CC0")),
                scene=0, scenes=[dict(nodes=scene_nodes)], nodes=nodes, meshes=[dict(name="Owner", primitives=[prim])],
                skins=[skin], materials=[material], textures=textures, images=images, animations=animations,
                buffers=[dict(byteLength=len(binary))], bufferViews=views, accessors=accessors)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    Path(out_path).parent.mkdir(parents=True, exist_ok=True)
    Path(out_path).write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(binary), len(text), b"JSON")
                               + text + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    print("wrote %s, %.1f MB" % (out_path, Path(out_path).stat().st_size / 1e6))


if __name__ == "__main__":
    build(*sys.argv[1:5])
