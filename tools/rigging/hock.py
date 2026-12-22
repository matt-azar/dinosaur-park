#!/usr/bin/env python3
"""Give a rigged dinosaur's hind legs an ankle that bends.

rig.py binds a leg to thigh, shin and foot. An animal that walks on its toes
has one more joint, the hock, halfway down what the rig calls the shin. This
adds a `hock_` bone from there to the foot and shares the shin's skin out
between the two. The bone hangs from the shin beside the foot, so the clips
stay as they are and the game bends it after placing the foot (dino_hock.zig).

Usage: hock.py MODEL.glb [...]     (rig.py runs it on the models in LEGGY)
"""

import json
import struct
import sys
from pathlib import Path

import numpy as np

# Models that stand on their toes with a hock that shows. The heavy
# four-legged animals have short, upright feet that hide it.
LEGGY = ("tyrannosaur", "theropod", "raptor", "spinosaur", "thescelosaur", "hadrosaur")
# How far down the shin the hock sits, and over how much of it the skin is shared.
PLACE = 0.55
BLEND = 0.17
TYPES = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def add(path):
    raw = path.read_bytes()
    size = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20 : 20 + size])
    binary = bytearray(raw[28 + size :])

    def read(index):
        a = doc["accessors"][index]
        start = doc["bufferViews"][a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
        width = WIDTHS[a["type"]]
        return np.frombuffer(binary, TYPES[a["componentType"]], a["count"] * width, start).reshape(-1, width).copy()

    def replace(index, values):
        # Same length: in place. Longer: at the end, and the old bytes stay
        # unused (one small matrix list).
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        data = np.asarray(values, TYPES[a["componentType"]]).tobytes()
        if len(data) != view["byteLength"]:
            binary.extend(bytes(-len(binary) % 4))
            view.update(byteOffset=len(binary), byteLength=len(data))
            binary.extend(data)
            a["count"] = len(values)
        else:
            start = view.get("byteOffset", 0)
            binary[start : start + len(data)] = data

    skin = doc["skins"][0]
    nodes = doc["nodes"]
    names = [nodes[j]["name"] for j in skin["joints"]]
    if any(n.startswith("hock_") for n in names):
        return False
    attributes = doc["meshes"][0]["primitives"][0]["attributes"]
    v, ids, weights = (read(attributes[k]) for k in ("POSITION", "JOINTS_0", "WEIGHTS_0"))
    binds = read(skin["inverseBindMatrices"])
    place = {n: -b[12:15] for n, b in zip(names, binds, strict=True)}
    for shin in [n for n in names if n.startswith("shin_") and "front" not in n]:
        tag = shin.split("_", 1)[1]
        knee, ankle = place[shin], place["foot_" + tag]
        down = ankle - knee
        along = (v - knee) @ down / (down @ down)
        share = np.where(ids == names.index(shin), weights, 0)
        # The middle of the leg's own cross section at the hock.
        ring = v[(share.sum(1) > 0.5) & (abs(along - PLACE) < 0.06)]
        hock = (ring.min(0) + ring.max(0)) / 2
        lower = np.clip((along - PLACE) / BLEND + 0.5, 0, 1)
        lower = lower * lower * (3 - 2 * lower)
        moved = share.sum(1) * lower
        bone = len(names)
        names.append("hock_" + tag)
        weights -= share * lower[:, None]
        # Every vertex keeps four influences: the weakest makes room.
        slot = weights.argmin(1)
        rows = np.flatnonzero(moved > 0.002)
        ids[rows, slot[rows]] = bone
        weights[rows, slot[rows]] = moved[rows]
        parent = next(i for i, n in enumerate(nodes) if n.get("name") == shin)
        nodes[parent].setdefault("children", []).append(len(nodes))
        skin["joints"].append(len(nodes))
        nodes.append(dict(name="hock_" + tag, translation=(hock - knee).tolist()))
        bind = np.eye(4, dtype="<f4")
        bind[3, :3] = -hock
        binds = np.vstack([binds, bind.reshape(1, 16)])
    weights /= weights.sum(1, keepdims=True)
    replace(attributes["JOINTS_0"], ids)
    replace(attributes["WEIGHTS_0"], weights)
    replace(skin["inverseBindMatrices"], binds)
    doc["buffers"][0]["byteLength"] = len(binary)
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    binary.extend(bytes(-len(binary) % 4))
    head = struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(binary), len(text), b"JSON")
    path.write_bytes(head + text + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    return True


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1].startswith("-"):
        sys.exit(__doc__)
    for name in sys.argv[1:]:
        print(name, "has a hock now" if add(Path(name)) else "already has one")
