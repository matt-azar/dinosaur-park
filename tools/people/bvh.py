"""Read a BVH motion file (the CMU Graphics Lab conversion by B. Hahne).

    joints, frames, frame_time = read_bvh(path)
    pos, rot = forward(joints, frames)   # world positions (F, J, 3), rotations (F, J, 3, 3)

Each joint is a dict with name, parent index, offset and channel names. Rotations follow
the file's channel order as intrinsic turns (CMU: Z, then Y, then X, in degrees).
"""
import numpy as np


def read_bvh(path):
    lines = open(path).read().split("\n")
    joints, stack, i = [], [], 0
    while not lines[i].strip().startswith("MOTION"):
        words = lines[i].split()
        if words and words[0] in ("ROOT", "JOINT"):
            joints.append(dict(name=words[1], parent=stack[-1] if stack else None,
                               offset=np.zeros(3), channels=[]))
            pending = len(joints) - 1
        elif words and words[0] == "End":
            pending = None
        elif words and words[0] == "{":
            stack.append(pending)
        elif words and words[0] == "}":
            stack.pop()
        elif words and words[0] == "OFFSET" and pending is not None:
            joints[pending]["offset"] = np.array([float(w) for w in words[1:4]])
        elif words and words[0] == "CHANNELS":
            joints[pending]["channels"] = words[2:]
        i += 1
    count = int(lines[i + 1].split()[1])
    frame_time = float(lines[i + 2].split()[2])
    frames = np.array([[float(w) for w in line.split()] for line in lines[i + 3:i + 3 + count]])
    return joints, frames, frame_time


def _turn(axis, deg):
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    m = np.zeros(a.shape + (3, 3))
    m[..., 0, 0] = m[..., 1, 1] = m[..., 2, 2] = 1
    j, k = {"X": (1, 2), "Y": (2, 0), "Z": (0, 1)}[axis]
    m[..., j, j] = c
    m[..., j, k] = -s
    m[..., k, j] = s
    m[..., k, k] = c
    return m


def forward(joints, frames):
    n = len(frames)
    pos = np.zeros((n, len(joints), 3))
    rot = np.zeros((n, len(joints), 3, 3))
    col = 0
    for j, joint in enumerate(joints):
        local = np.broadcast_to(np.eye(3), (n, 3, 3)).copy()
        move = np.broadcast_to(joint["offset"], (n, 3)).copy()
        for ch in joint["channels"]:
            if ch.endswith("position"):
                move[:, "XYZ".index(ch[0])] += frames[:, col]
            else:
                local = local @ _turn(ch[0], frames[:, col])
            col += 1
        p = joint["parent"]
        if p is None:
            rot[:, j] = local
            pos[:, j] = move
        else:
            rot[:, j] = rot[:, p] @ local
            pos[:, j] = pos[:, p] + np.einsum("fab,fb->fa", rot[:, p], move)
    return pos, rot
