"""One Quetzalcoatlus for the ground and the air (Matt, 2026-12-20).

The source (fal, 2026-12-20) stands on its hind legs with both wings spread
wide, so the wing membrane exists in the mesh. This module binds that mesh to
the runtime skeleton plus two wing-finger bones a side, then folds it: the body
pitches down, the arms come down to stand on the hands as front legs and each
wing finger folds up along its arm with the membrane flat against the flank.
The folded mesh is what rig.py writes as the rest pose, so walking, hit shapes,
distant levels and falls see an ordinary quadruped.

The "fly" clip turns every bone back to the spread pose with the body level,
the neck forward and the legs trailing. DinoRig.fly plays it and beats the
wings about the shoulders. Called from rig.write_model for "pterosaur".
"""

import numpy as np
from scipy.spatial.transform import Rotation

# Landmarks on the source scaled to SOURCE_LENGTH (beak tip to rump along Z,
# meters, +Z forward, Y up, ground at 0), left side (+X). The right side
# mirrors X. Measured from slices of the mesh (spread wing leading edge, leg
# columns). fit.py scales the source to 7.12 m so the span is 10 m.
SOURCE_LENGTH = 6.0
HIP = (0.0, 1.75, -1.45)
CHEST = (0.0, 2.62, 0.05)
NECK = (0.0, 3.40, 0.62)
SKULL = (0.0, 4.40, 0.95)
HINGE = (0.0, 4.08, 1.32)
NOSE = (0.0, 3.10, 3.62)
TAIL = [(0.0, 1.72, -1.72), (0.0, 1.66, -1.95), (0.0, 1.61, -2.12), (0.0, 1.57, -2.25), (0.0, 1.53, -2.37)]
LEG = [(0.40, 1.62, -1.42), (0.43, 0.95, -1.42), (0.42, 0.22, -1.60), (0.45, 0.03, -1.12)]  # hip knee ankle toe
ARM = [(0.45, 2.62, 0.00), (1.30, 2.92, 0.18), (2.15, 3.25, 0.62), (2.22, 3.42, 1.08)]  # shoulder elbow wrist claws
FINGER = [(2.15, 3.25, 0.62), (3.20, 3.12, 0.72), (4.20, 2.85, 0.68)]  # wrist, knuckle, tip

# The fold. The body pitches nose down about the hips; neck and legs keep
# their world angle. Each hand stands this far out and ahead of its shoulder.
PITCH = np.radians(23)
WRIST = (0.74, 0.34, 0.45)  # x, height, ahead of the shoulder (folded)
# The folded wing finger stands almost upright from the wrist, leaning this
# much back and out (per unit up), its membrane flat along the flank.
FINGER_BACK = 0.22
FINGER_OUT = 0.06
# Flight: the whole animal is turned level, the neck reaches forward and the
# hind legs trail.
LEVEL = np.radians(29)
NECK_FORWARD = np.radians(25)
HEAD_UP = np.radians(-62)
TRAIL = np.radians(52)
# Membrane from this far out (|x|, meters, a ramp) folds with the arm.
OFF_BODY = (0.62, 0.9)


def rx(angle):
    return Rotation.from_rotvec([angle, 0, 0])


def frame(direction, normal):
    d = np.asarray(direction, float)
    d = d / np.linalg.norm(d)
    n = np.asarray(normal, float) - d * np.dot(normal, d)
    n /= np.linalg.norm(n)
    return np.stack([d, n, np.cross(d, n)], 1)


def turn(d_from, n_from, d_to, n_to):
    """The rotation taking one bone frame (direction, membrane normal) to another."""
    return Rotation.from_matrix(frame(d_to, n_to) @ frame(d_from, n_from).T)


def two_bone(start, upper, lower, goal, pole):
    """Elbow position for a two-bone limb from start to goal, bending toward pole."""
    to = goal - start
    reach = np.linalg.norm(to)
    reach = min(reach, (upper + lower) * 0.999)
    axis = to / np.linalg.norm(to)
    along = (upper**2 - lower**2 + reach**2) / (2 * reach)
    out = np.sqrt(max(upper**2 - along**2, 0))
    side = pole - axis * np.dot(pole, axis)
    side /= np.linalg.norm(side)
    return start + axis * along + side * out


def skeleton():
    """Spread-pose joints: name -> (parent, start, end), in source coordinates."""
    p = lambda t: np.array(t, float)  # noqa: E731
    j = {}
    j["body"] = (None, p(HIP), p(CHEST))
    for i in range(4):
        j[f"tail{i + 1}"] = ("body" if i == 0 else f"tail{i}", p(TAIL[i]), p(TAIL[i + 1]))
    j["neck1"] = ("body", p(CHEST), p(NECK))
    j["neck2"] = ("neck1", p(NECK), p(SKULL))
    j["head"] = ("neck2", p(SKULL), p(NOSE))
    jaw_tip = p(NOSE) - (0, 0.24, 0)
    j["jaw"] = ("head", p(HINGE), jaw_tip)
    mirror = np.array([-1.0, 1, 1])
    for tag, sign in (("hind_R", mirror), ("hind_L", 1)):
        hip, knee, ankle, toe = (p(q) * sign for q in LEG)
        j["thigh_" + tag] = ("body", hip, knee)
        j["shin_" + tag] = ("thigh_" + tag, knee, ankle)
        j["foot_" + tag] = ("shin_" + tag, ankle, toe)
    for tag, sign in (("front_R", mirror), ("front_L", 1)):
        shoulder, elbow, wrist, claws = (p(q) * sign for q in ARM)
        j["thigh_" + tag] = ("body", shoulder, elbow)
        j["shin_" + tag] = ("thigh_" + tag, elbow, wrist)
        j["foot_" + tag] = ("shin_" + tag, wrist, claws)
    for side, sign in (("R", mirror), ("L", 1)):
        wrist, knuckle, tip = (p(q) * sign for q in FINGER)
        j["wing1_" + side] = ("shin_front_" + side, wrist, knuckle)
        j["wing2_" + side] = ("wing1_" + side, knuckle, tip)
    return j


def membrane_normals(v, ids, weights, j):
    """The plane of the membrane each arm bone carries, as its upward normal."""
    names = list(j)
    normals = {}
    for name in names:
        if not name.startswith(ARM_BONES) or name.startswith("foot_"):
            continue
        k = names.index(name)
        w = np.where(ids == k, weights, 0).sum(1)
        pick = w > 0.5
        points = v[pick]
        if len(points) < 20:
            continue
        centered = points - np.average(points, axis=0, weights=w[pick])
        _, _, axes = np.linalg.svd(centered * np.sqrt(w[pick])[:, None], full_matrices=False)
        n = axes[2] * np.sign(axes[2][1])
        normals[name] = n
    return normals


def fold_rotations(j, normals=None, wrist_height=WRIST[1]):
    """Global rotation of each bone from the spread pose to the folded one."""
    normals = normals or {}
    q = {name: Rotation.identity() for name in j}
    q["body"] = rx(PITCH)
    for name in ("tail1", "tail2", "tail3", "tail4"):
        q[name] = q["body"]
    hip = j["body"][1]

    def place(name, point):  # a spread point carried by its bone's parent chain
        parent = j[name][0]
        start = j[parent][1]
        return folded[parent] + q[parent].apply(point - start)

    folded = {"body": hip}
    for side in ("R", "L"):
        x = 1.0 if side == "L" else -1.0
        shoulder = place("thigh_front_" + side, j["thigh_front_" + side][1])
        _, s, e = j["thigh_front_" + side]
        _, _, w = j["shin_front_" + side]
        _, _, c = j["foot_front_" + side]
        goal = np.array([x * WRIST[0], wrist_height, shoulder[2] + WRIST[2]])
        upper, lower = np.linalg.norm(e - s), np.linalg.norm(w - e)
        # A straight arm cannot reach further when the walk or the ground
        # asks it to: keep the elbow bent.
        assert np.linalg.norm(goal - shoulder) < 0.95 * (upper + lower), "fold: the hand is out of reach"
        elbow = two_bone(shoulder, upper, lower, goal, np.array([x, 0, -0.7]))
        wrist = elbow + (goal - elbow) / np.linalg.norm(goal - elbow) * np.linalg.norm(w - e)
        out = np.array([x, 0, 0])
        up = np.array([0, 1.0, 0])
        plane = lambda bone: normals.get(bone + side, up)  # noqa: E731
        q["thigh_front_" + side] = turn(e - s, plane("thigh_front_"), elbow - shoulder, out)
        q["shin_front_" + side] = turn(w - e, plane("shin_front_"), wrist - elbow, out)
        # The hand reaches forward and down to the ground, claws ahead.
        q["foot_front_" + side] = turn(c - w, up, np.array([x * 0.12, -0.85, 0.5]), out)
        # The wing finger lies back along the forearm, tip up past the shoulder.
        along = np.array([x * FINGER_OUT, 1.0, -FINGER_BACK])
        _, k, t = j["wing2_" + side]
        # Folded back over itself, the finger's upper face turns to the body,
        # so its membrane hangs back and down toward the flank.
        q["wing1_" + side] = turn(k - w, plane("wing1_"), along, -out)
        q["wing2_" + side] = turn(t - k, plane("wing2_"), along + np.array([x * 0.02, 0.0, -0.06]), -out)
    return q


ARM_BONES = ("thigh_front_", "shin_front_", "foot_front_", "wing1_", "wing2_")


def tighten(v, ids, weights, names):
    """Membrane off the body follows the arm bone at its own place along the
    span, so the whole sheet folds up with the arm and finger instead of
    hanging out from the flank and hips. Returns new (ids, weights)."""
    index = {n: i for i, n in enumerate(names)}
    a = np.abs(v[:, 0])
    side = np.where(v[:, 0] < 0, "R", "L")
    knots = [ARM[0][0], ARM[1][0], ARM[2][0], FINGER[1][0]]
    chain = ["thigh_front_", "shin_front_", "wing1_", "wing2_"]
    blend = 0.12
    span = np.zeros((len(v), len(names)))
    for k, bone in enumerate(chain):
        lo = -np.inf if k == 0 else knots[k]
        hi = np.inf if k == len(chain) - 1 else knots[k + 1]
        share = np.clip((a - lo) / (2 * blend) + 0.5, 0, 1) * np.clip((hi - a) / (2 * blend) + 0.5, 0, 1)
        for tag in ("R", "L"):
            span[side == tag, index[bone + tag]] += share[side == tag]
    span /= np.maximum(span.sum(1, keepdims=True), 1e-9)
    old = np.zeros_like(span)
    np.put_along_axis(old, ids.astype(int), weights, axis=1)
    # Hind legs and the membrane's own hold at the ankle stay as they are.
    leg = np.zeros(len(v))
    for tag in ("hind_R", "hind_L"):
        for part in ("thigh_", "shin_", "foot_"):
            leg += old[:, index[part + tag]]
    hold = np.clip((leg - 0.3) / 0.4, 0, 1) * np.clip((1.6 - v[:, 1]) / 0.4, 0, 1)
    # So do the hands, which the animal walks on.
    hand = sum(old[:, index["foot_front_" + tag]] for tag in ("R", "L"))
    hold = np.maximum(hold, np.clip((hand - 0.2) / 0.3, 0, 1))
    r = np.clip((a - OFF_BODY[0]) / (OFF_BODY[1] - OFF_BODY[0]), 0, 1) * (1 - hold)
    mixed = old * (1 - r[:, None]) + span * r[:, None]
    top = np.argsort(-mixed, axis=1)[:, :4]
    w = np.take_along_axis(mixed, top, axis=1)
    return top.astype(ids.dtype), (w / w.sum(1, keepdims=True)).astype(np.float32)


def fold(v, normals, ids, weights, j):
    """v is the source at any size: j (skeleton()) is scaled with it."""
    """Folded vertices, normals and joints, the tightened weights and the fly
    clip's local rotations."""
    size = np.ptp(v[:, 2]) / SOURCE_LENGTH
    v = v / size
    names = list(j)
    ids, weights = tighten(v, ids, weights, names)
    normals_ = membrane_normals(v, ids, weights, j)
    # The claws must touch the ground as the hind toes do: fold once,
    # measure how high the lowest claw stands and lower the wrists by it.
    hands = np.isin(ids[np.arange(len(ids)), weights.argmax(1)], [names.index("foot_front_R"), names.index("foot_front_L")])
    feet = np.isin(ids[np.arange(len(ids)), weights.argmax(1)], [names.index("foot_hind_R"), names.index("foot_hind_L")])
    wrist = WRIST[1]
    for _ in range(3):
        q = fold_rotations(j, normals_, wrist)
        posed = skin_all(v, ids, weights, j, q, names)
        wrist -= posed[hands, 1].min() - posed[feet, 1].min()
    start = {}
    for name in names:  # parents come first
        parent, s, _ = j[name]
        if parent is None:
            start[name] = s.copy()
        else:
            start[name] = start[parent] + q[parent].apply(s - j[parent][1])
    out_v = np.zeros_like(v, dtype=float)
    out_n = np.zeros_like(normals, dtype=float)
    for k, name in enumerate(names):
        w = np.where(ids == k, weights, 0).sum(1)
        if not w.any():
            continue
        out_v += w[:, None] * (q[name].apply(v - j[name][1]) + start[name])
        out_n += w[:, None] * q[name].apply(normals)
    out_n /= np.maximum(np.linalg.norm(out_n, axis=1, keepdims=True), 1e-12)
    joints = {}
    for name in names:
        parent, s, e = j[name]
        joints[name] = (parent, start[name] * size, (start[name] + q[name].apply(e - s)) * size)
    out_v *= size
    return out_v.astype(np.float32), out_n.astype(np.float32), joints, ids, weights, fly_pose(j, q)


def skin_all(v, ids, weights, j, q, names):
    start = {}
    for name in names:
        parent, s, _ = j[name]
        start[name] = s.copy() if parent is None else start[parent] + q[parent].apply(s - j[parent][1])
    out = np.zeros_like(v, dtype=float)
    for k, name in enumerate(names):
        w = np.where(ids == k, weights, 0).sum(1)
        if w.any():
            out += w[:, None] * (q[name].apply(v - j[name][1]) + start[name])
    return out


def fly_pose(j, q):
    """Local rotations (folded rest frames) halfway open and of the gliding pose."""
    spread = {name: rot.inv() for name, rot in q.items()}  # back to the source pose
    level = rx(LEVEL)
    glide = {name: level * rot for name, rot in spread.items()}
    for name in ("neck1",):
        glide[name] = glide[name] * rx(NECK_FORWARD)
    glide["neck2"] = glide["neck1"] * spread["neck1"].inv() * spread["neck2"]
    glide["head"] = glide["neck2"] * spread["neck2"].inv() * spread["head"] * rx(HEAD_UP)
    glide["jaw"] = glide["head"] * spread["head"].inv() * spread["jaw"]
    for tag in ("hind_R", "hind_L"):
        glide["thigh_" + tag] = glide["thigh_" + tag] * rx(TRAIL)
        glide["shin_" + tag] = glide["thigh_" + tag] * spread["thigh_" + tag].inv() * spread["shin_" + tag]
        glide["foot_" + tag] = glide["shin_" + tag] * spread["shin_" + tag].inv() * spread["foot_" + tag] * rx(0.4)
    local = {}
    for name, (parent, _, _) in j.items():
        local[name] = glide[name] if parent is None else glide[parent].inv() * glide[name]
    # Halfway: each wing finger turns nearly half a circle as it opens.
    # Of the two ways round, take the one that swings the tip up, over the
    # raised arm, so it never sweeps the ground (DinoRig.fly).
    # Every other bone turns half its way (DinoRig.fly slerps through this key).
    middle = {name: Rotation.from_rotvec(rot.as_rotvec() / 2) for name, rot in local.items()}
    for side in ("R", "L"):
        name = "wing1_" + side
        turn = local[name].as_rotvec()
        angle = np.linalg.norm(turn)
        axis = turn / angle
        _, s, e = j[name]
        folded = q[name].apply(e - s)
        arm = glide[j[name][0]]
        ways = [Rotation.from_rotvec(axis * angle / 2), Rotation.from_rotvec(-axis * (2 * np.pi - angle) / 2)]
        middle[name] = max(ways, key=lambda way: (arm * way).apply(folded)[1])
    return middle, local
