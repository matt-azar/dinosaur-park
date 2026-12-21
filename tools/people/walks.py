"""Motion-captured walks for the near-camera crowd (item-195 follow-up).

    uv run --with numpy --with scipy python tools/people/walks.py [CACHE_DIR]

Fetches walking and running takes from the CMU Graphics Lab Motion Capture Database
(mocap.cs.cmu.edu, BVH conversion by B. Hahne, mirrored at github.com/una-dinosauria/cmu-mocap;
"free for use in research and commercial projects worldwide", see assets/licenses/credits.txt),
retargets them onto the crowd's rigged skeleton and writes
src/presentation/animation/crowd_walks.bin, which `crowd_gait.zig` samples on the crowd's own
phase and stride.

For each take: the straight, steady strides are found (one stride runs from one maximum of the
right thigh's forward swing to the next), each is turned to face +Z, resampled to KEYS keys and
the strides are averaged, then the loop is closed. Each crowd bone is turned so it points where
the actor's bone points. The crowd's bodies stand with straight legs and their arms hanging
straight down, whatever their fitted joints say (clothes and packs pull the joint estimates
several degrees off), so the actor's T-pose legs and arms are mapped onto straight-down limbs.
The forearms hang about 15 degrees forward of that (the game straightens them). The legs are set as far apart as the actor's, the arms hang at least a little clear of the
body, the trunk keeps only the actor's movement about their mean posture, and the pelvis
carries the actor's sway and surge. The game stands each body's legs upright first (the crowd
stands with its feet apart) and keeps the lowest foot on the ground itself.

Stored per take: the stride angle the crowd would use for that step length (`people.Motion.stride`:
a stride covers 4 sin(stride) leg lengths), and per key the turn of each driven joint relative
to its parent (the same rule as `crowd_gait.Body`) and the pelvis offset in hip heights.
Walkers (one person's set of takes, slow to fast, ending in a run) group the takes by age and build.

Binary layout (little endian): "CWK2", u16 takes, u16 keys, u16 joints, u16 walkers; per joint
u8 length + name; per take f32 stride, keys x joints x 4 i16 quaternion (x, y, z, w; / 32767),
keys x 3 i16 pelvis offset (/ 8192 hip heights, y unused); per walker u8 kind (0 adult, 1 senior,
2 child, 3 heavy), u8 count, count x u8 take.
"""
import math
import struct
import sys
import urllib.request
from pathlib import Path

import numpy as np
from scipy.signal import find_peaks
from scipy.spatial.transform import Rotation as R

sys.path.insert(0, str(Path(__file__).resolve().parent))
from bvh import forward, read_bvh  # noqa: E402
from owner import accessor, read_glb  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
BODY = ROOT / "assets/standalone/people/rigged_0.glb"
OUT = ROOT / "src/presentation/animation/crowd_walks.bin"
MIRROR = "https://raw.githubusercontent.com/una-dinosauria/cmu-mocap/master/data/%03d/%s.bvh"
KEYS = 32

# Takes (CMU subject_trial) and the strides to keep (None = every steady one).
TAKES = {
    "07_03": None, "07_02": None, "07_12": None,   # subject 7: walk, walk, brisk walk
    "08_04": None, "08_02": None,                  # subject 8: slow walk, walk
    "16_15": None, "16_47": None,                  # subject 16: walks
    "35_28": None, "35_03": None, "35_17": None,   # subject 35: walks, run
    "91_29": None, "91_27": None,                  # subject 91: normal, slow walk
    "02_01": None, "02_03": None,                  # subject 2: walk, run
}
# Slow to fast, a run last.
WALKERS = [
    (0, ["07_03", "07_02", "07_12", "35_17"]),
    (0, ["08_04", "08_02", "02_03"]),
    (0, ["16_15", "16_47", "02_03"]),
    (0, ["35_28", "35_03", "35_17"]),
    (0, ["02_01", "91_29", "02_03"]),
    (1, ["91_27", "08_04", "02_03"]),
    (1, ["91_27", "07_03", "02_03"]),
    (2, ["16_15", "07_12", "35_17"]),
    (2, ["02_01", "08_02", "02_03"]),
    (3, ["91_27", "16_47", "02_03"]),
]

# Crowd joint: (actor joint, actor joint it points to or None to follow the actor's turn).
MAP = {
    "pelvis": ("Hips", None),
    "spine_01": ("LowerBack", "Spine"),
    "spine_02": ("Spine", "Spine1"),
    "spine_03": ("Spine1", "Neck1"),
    "neck_01": ("Neck1", "Head"),
    "Head": ("Head", None),
}
for side, Side in (("l", "Left"), ("r", "Right")):
    MAP.update({
        "clavicle_" + side: (Side + "Shoulder", Side + "Arm"),
        "upperarm_" + side: (Side + "Arm", Side + "ForeArm"),
        "lowerarm_" + side: (Side + "ForeArm", Side + "Hand"),
        "thigh_" + side: (Side + "UpLeg", Side + "Leg"),
        "calf_" + side: (Side + "Leg", Side + "Foot"),
        "foot_" + side: (Side + "Foot", Side + "ToeBase"),
        "ball_" + side: (Side + "ToeBase", None),
    })
TRUNK = ("pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head", "clavicle_l", "clavicle_r")
# Crowd joint each points to, for its bind direction.
TOWARD = {"spine_01": "spine_02", "spine_02": "spine_03", "spine_03": "neck_01", "neck_01": "Head"}
for side in "lr":
    TOWARD.update({"clavicle_" + side: "upperarm_" + side, "upperarm_" + side: "lowerarm_" + side,
                   "lowerarm_" + side: "hand_" + side, "thigh_" + side: "calf_" + side,
                   "calf_" + side: "foot_" + side, "foot_" + side: "ball_" + side})
# Limbs the crowd holds straight down as it stands.
DOWN = [b + s for s in "lr" for b in ("thigh_", "calf_", "upperarm_", "lowerarm_")]
# The least mean distance between the ankles, in leg lengths.
STEP_WIDTH = 0.14
# The least mean lean of the upper arms away from the body, radians.
ARM_CLEAR = math.radians(5)


def fetch(take, cache):
    path = cache / (take + ".bvh")
    if not path.exists():
        subject = int(take.split("_")[0])
        urllib.request.urlretrieve(MIRROR % (subject, take), path)
    return path


def unit(v):
    return v / np.linalg.norm(v, axis=-1, keepdims=True)


def between(a, b):
    """The smallest turn taking direction a to direction b."""
    a, b = unit(a), unit(b)
    axis = np.cross(a, b)
    s = np.linalg.norm(axis)
    if s < 1e-9:
        return np.eye(3)
    return R.from_rotvec(axis / s * np.arctan2(s, np.dot(a, b))).as_matrix()


class Body:
    """The reference crowd body: bind joints and skin."""

    def __init__(self, path):
        doc, blob = read_glb(path)
        skin = doc["skins"][0]
        nodes = skin["joints"]
        self.names = [doc["nodes"][j]["name"] for j in nodes]
        parent = {c: i for i, nd in enumerate(doc["nodes"]) for c in nd.get("children", [])}
        self.parent = [nodes.index(parent[j]) if parent.get(j) in nodes else None for j in nodes]
        ibm = accessor(doc, blob, skin["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1)
        self.at = np.array([np.linalg.inv(m)[:3, 3] for m in ibm])
        prim = doc["meshes"][0]["primitives"][0]["attributes"]
        self.v = accessor(doc, blob, prim["POSITION"])
        self.joints = accessor(doc, blob, prim["JOINTS_0"]).astype(int)
        self.weights = accessor(doc, blob, prim["WEIGHTS_0"])
        self.ix = {n: i for i, n in enumerate(self.names)}

    def chain(self, turns, pelvis_move):
        """Model-space matrices from per-joint turns about bind joints (crowd_gait's rule)."""
        out = np.zeros((len(self.names), 4, 4))
        for i, p in enumerate(self.parent):
            t = np.eye(4)
            t[:3, :3] = turns[i]
            t[:3, 3] = self.at[i] - turns[i] @ self.at[i]
            if i == self.ix["pelvis"]:
                t[:3, 3] += pelvis_move
            out[i] = (out[p] if p is not None else np.eye(4)) @ t
        return out

    def lowest(self, mats):
        m = np.einsum("vk,vkab->vab", self.weights, mats[self.joints])
        return (np.einsum("vab,vb->va", m[:, :3, :3], self.v) + m[:, :3, 3])[:, 1].min()


def strides(pos, ix, dt):
    """Steady straight strides: (start, end) frames from right thigh maximum to the next."""
    side = pos[:, ix["LeftUpLeg"]] - pos[:, ix["RightUpLeg"]]
    side[:, 1] = 0
    side = unit(side)
    ahead = -np.cross(side, [0, 1, 0])
    thigh = unit(pos[:, ix["RightLeg"]] - pos[:, ix["RightUpLeg"]])
    swing = np.einsum("fa,fa->f", thigh, ahead)
    peaks, _ = find_peaks(swing, distance=int(0.5 / dt), prominence=0.2)
    other = unit(pos[:, ix["LeftLeg"]] - pos[:, ix["LeftUpLeg"]])
    lefts, _ = find_peaks(np.einsum("fa,fa->f", other, ahead), distance=int(0.5 / dt), prominence=0.2)
    if len(peaks) >= 2:
        period = int(round(np.median(np.diff(peaks))))
    else:
        steps = np.diff(np.sort(np.concatenate([peaks, lefts])))
        if len(steps) == 0:
            return []
        period = int(round(2 * np.median(steps)))
    # Short takes (the runs) hold one maximum: take a stride on either side of it.
    windows = []
    for r in peaks:
        for a in (r, r - period):
            if 0 <= a and a + period < len(swing) and all(abs(a - w) > period // 2 for w, _ in windows):
                windows.append((a, a + period))
    found = []
    for a, b in sorted(windows):
        hips = pos[a:b + 1, ix["Hips"]][:, [0, 2]]
        travel = np.linalg.norm(hips[-1] - hips[0])
        path = np.linalg.norm(np.diff(hips, axis=0), axis=1).sum()
        # Straight: the path is barely longer than the chord; heading change small.
        h0 = np.arctan2(ahead[a, 0], ahead[a, 2])
        h1 = np.arctan2(ahead[b, 0], ahead[b, 2])
        turn = abs((h1 - h0 + np.pi) % (2 * np.pi) - np.pi)
        if travel > 0 and path / travel < 1.1 and turn < np.radians(15):
            found.append((a, b, travel, (b - a) * dt))
    if not found:
        return []
    travel = np.median([f[2] for f in found])
    period = np.median([f[3] for f in found])
    return [(a, b) for a, b, d, t in found if abs(d / travel - 1) < 0.12 and abs(t / period - 1) < 0.12]


def retarget(take, path, body):
    joints, frames, dt = read_bvh(path)
    pos, rot = forward(joints, frames)
    ix = {j["name"]: i for i, j in enumerate(joints)}
    # Frame 0 is the conversion's T-pose facing +Z.
    leg = pos[0, ix["Hips"], 1] - min(pos[0, ix["LeftToeBase"], 1], pos[0, ix["LeftFoot"], 1])
    rest = rot[0]
    found = strides(pos[1:], ix, dt)
    if not found:
        raise SystemExit("%s: no steady stride" % take)
    # Bind directions of the crowd and rest directions of the actor.
    fit = {}
    for name, (src, toward) in MAP.items():
        if toward is None:
            fit[name] = np.eye(3)
        else:
            down = np.array([0.0, -1, 0]) if name in DOWN else body.at[body.ix[TOWARD[name]]] - body.at[body.ix[name]]
            fit[name] = between(pos[0, ix[toward]] - pos[0, ix[src]], down)
    keys_g, keys_root, lengths, widths = [], [], [], []
    for a, b in found:
        a, b = a + 1, b + 1
        hips = pos[a:b + 1, ix["Hips"]]
        ahead = hips[-1] - hips[0]
        ahead[1] = 0
        lengths.append(np.linalg.norm(ahead) / leg)
        across = np.cross([0.0, 1, 0], ahead / np.linalg.norm(ahead))
        widths.append(((pos[a:b, ix["LeftFoot"]] - pos[a:b, ix["RightFoot"]]) @ across).mean() / leg)
        face = between(ahead, np.array([0.0, 0, 1]))
        t = np.linspace(0, 1, KEYS + 1)
        frame = a + t * (b - a)
        lo = np.floor(frame).astype(int)
        hi = np.minimum(lo + 1, len(pos) - 1)
        w = frame - lo
        glob = {}
        for name, (src, _) in MAP.items():
            q0 = R.from_matrix(face @ rot[lo, ix[src]] @ rest[ix[src]].T)
            q1 = R.from_matrix(face @ rot[hi, ix[src]] @ rest[ix[src]].T)
            mix = []
            for k in range(KEYS + 1):
                pair = R.concatenate([q0[k], q1[k]])
                mix.append(pair.mean(weights=[1 - w[k], w[k]]).as_matrix())
            glob[name] = np.array(mix) @ fit[name].T
        hp = pos[lo, ix["Hips"]] * (1 - w)[:, None] + pos[hi, ix["Hips"]] * w[:, None]
        line = hp[0] + t[:, None] * (hp[-1] - hp[0])
        keys_root.append(((hp - line) @ face.T) / leg)
        keys_g.append(glob)
    # Average the strides joint by joint.
    glob = {}
    for name in MAP:
        stack = np.array([g[name] for g in keys_g])
        glob[name] = np.array([R.from_matrix(stack[:, k]).mean().as_matrix() for k in range(KEYS + 1)])
    root = np.mean(keys_root, axis=0)
    # The trunk keeps the body's own posture (a stooped senior stays stooped): only the
    # actor's movement about their mean posture is kept.
    for name in TRUNK:
        mean = R.from_matrix(glob[name]).mean().as_matrix()
        glob[name] = glob[name] @ mean.T
    # Arms hang a little clear of the body on average, so hands do not brush through hips.
    for side, sign in (("l", 1.0), ("r", -1.0)):
        dirs = glob["upperarm_" + side][:, :, 1] * -1
        lean = sign * np.arctan2(dirs[:, 0], -dirs[:, 1]).mean()
        if lean < ARM_CLEAR:
            clear = R.from_rotvec([0, 0, sign * (ARM_CLEAR - lean)]).as_matrix()
            for m in ("upperarm_", "lowerarm_"):
                glob[m + side] = clear @ glob[m + side]
    # Step width: the crowd's hips are narrower than most actors', so the same leg angles
    # would cross the feet. Each leg turns about the hip until the ankles are as far apart
    # (in leg lengths) as the actor's, and never closer than a shoe's width.
    hip_h = body.at[body.ix["thigh_l"]][1]
    half = max(float(np.mean(widths)), STEP_WIDTH) / 2 * hip_h
    for side, sign in (("l", 1.0), ("r", -1.0)):
        hip, knee, ankle = (body.at[body.ix[n + side]] for n in ("thigh_", "calf_", "foot_"))
        upper, lower = np.linalg.norm(knee - hip), np.linalg.norm(ankle - knee)
        reach = -upper * glob["thigh_" + side][:, :, 1] - lower * glob["calf_" + side][:, :, 1]
        angle = (sign * half - hip[0] - reach[:, 0].mean()) / (upper + lower)
        widen = R.from_rotvec([0, 0, angle]).as_matrix()
        for m in ("thigh_", "calf_", "foot_", "ball_"):
            glob[m + side] = widen @ glob[m + side]
    # Local turns, as crowd_gait composes them.
    count = len(body.names)
    turns = np.broadcast_to(np.eye(3), (KEYS + 1, count, 3, 3)).copy()
    globals_all = np.broadcast_to(np.eye(3), (KEYS + 1, count, 3, 3)).copy()
    for i, p in enumerate(body.parent):
        name = body.names[i]
        g = glob[name] if name in glob else (globals_all[:, p] if p is not None else np.broadcast_to(np.eye(3), (KEYS + 1, 3, 3)))
        globals_all[:, i] = g
        parent_g = globals_all[:, p] if p is not None else np.broadcast_to(np.eye(3), (KEYS + 1, 3, 3))
        turns[:, i] = np.einsum("kba,kbc->kac", parent_g, g)
    # Close the loop: spread the gap between the last key and the first over the stride.
    driven = [body.ix[n] for n in MAP]
    for i in driven:
        gap = R.from_matrix(turns[0, i] @ turns[KEYS, i].T).as_rotvec()
        for k in range(KEYS + 1):
            turns[k, i] = R.from_rotvec(gap * k / KEYS).as_matrix() @ turns[k, i]
    root = root - np.outer(np.linspace(0, 1, KEYS + 1), root[-1] - root[0])
    move = root * hip_h
    move[:, 1] = 0
    offsets = move[:KEYS] / hip_h
    d = float(np.median(lengths))
    stride = float(np.arcsin(min(d / 4, 0.99)))
    quats = np.array([[R.from_matrix(turns[k, i]).as_quat() for i in driven] for k in range(KEYS)])
    print("%s: %d strides, %.2f leg lengths a stride, stride angle %.3f, ankles %.2f leg lengths apart"
          % (take, len(found), d, stride, float(np.mean(widths))))
    return stride, quats, offsets


def main():
    cache = Path(sys.argv[1] if len(sys.argv) > 1 else "/tmp/cmu-mocap")
    cache.mkdir(parents=True, exist_ok=True)
    body = Body(BODY)
    names = list(MAP)
    order = list(TAKES)
    baked = [retarget(t, fetch(t, cache), body) for t in order]
    out = bytearray(b"CWK2")
    out += struct.pack("<4H", len(order), KEYS, len(names), len(WALKERS))
    for n in names:
        out += struct.pack("<B", len(n)) + n.encode()
    for stride, quats, offsets in baked:
        out += struct.pack("<f", stride)
        q = np.where(quats[..., 3:4] < 0, -quats, quats)
        out += np.round(q * 32767).astype("<i2").tobytes()
        out += np.round(np.clip(offsets * 8192, -32767, 32767)).astype("<i2").tobytes()
    for kind, takes in WALKERS:
        idx = sorted((order.index(t) for t in takes[:-1]), key=lambda i: baked[i][0]) + [order.index(takes[-1])]
        out += struct.pack("<BB", kind, len(idx)) + bytes(idx)
    OUT.write_bytes(bytes(out))
    print("wrote %s (%d bytes)" % (OUT, len(out)))


if __name__ == "__main__":
    main()
