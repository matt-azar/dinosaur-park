"""Fit the owner's finger bones to his own hands (2026-12-12).

    uv run --with numpy --with scipy python tools/people/fix_hands.py assets/people/owner_park.glb [more.glb]

owner.py warps the fal model onto the mannequin only to borrow its skin weights. The hands do
not come out where the mannequin's are: the fal hand is shorter and lies some 7 to 9 cm in
front of the mannequin's finger bones, so nearly every finger vertex took the index finger's
weights, and as the clips curl the fingers each finger turned about a bone far off its own
line: long splayed claws (Matt, 2026-12-12). This moves each finger's and thumb's joints onto
the lines of the model's own fingers (the clips set only rotations there, so they still play)
and weights every hand vertex along its own finger. It works in place on a GLB from owner.py
and can be run again: the fingers are found from the mesh alone.
"""
import json
import struct
import sys

import numpy as np
from scipy.sparse import coo_matrix
from scipy.spatial.transform import Rotation as R

FINGERS = ("index", "middle", "ring", "pinky")
CT = {5126: np.float32, 5123: np.uint16, 5121: np.uint8, 5125: np.uint32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def read(path):
    d = open(path, "rb").read()
    n = struct.unpack("<I", d[12:16])[0]
    doc = json.loads(d[20:20 + n])
    off = 20 + n
    bl = struct.unpack("<I", d[off:off + 4])[0]
    return doc, bytearray(d[off + 8:off + 8 + bl])


def write(path, doc, blob):
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    blob = bytes(blob) + b"\0" * (-len(blob) % 4)
    out = struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob))
    out += struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + blob
    open(path, "wb").write(out)


def view(doc, blob, i):
    """The accessor as a writable array over the buffer."""
    a = doc["accessors"][i]
    bv = doc["bufferViews"][a["bufferView"]]
    dt, c = CT[a["componentType"]], NC[a["type"]]
    assert bv.get("byteStride", 0) in (0, np.dtype(dt).itemsize * c)
    o = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    return np.frombuffer(blob, dt, a["count"] * c, o).reshape(a["count"], c)


def local(nd):
    m = np.eye(4)
    m[:3, :3] = R.from_quat(nd.get("rotation", [0, 0, 0, 1])).as_matrix() * np.array(nd.get("scale", [1, 1, 1]))
    m[:3, 3] = nd.get("translation", [0, 0, 0])
    return m


def worlds(doc):
    parent = {c: i for i, nd in enumerate(doc["nodes"]) for c in nd.get("children", [])}
    out = {}

    def w(i):
        if i not in out:
            out[i] = (w(parent[i]) if i in parent else np.eye(4)) @ local(doc["nodes"][i])
        return out[i]
    for i in range(len(doc["nodes"])):
        w(i)
    return out, parent


def fix(path):
    doc, blob = read(path)
    skin = doc["skins"][0]
    joints = skin["joints"]
    names = [doc["nodes"][k]["name"] for k in joints]
    bone = {nm: i for i, nm in enumerate(names)}
    prim = doc["meshes"][0]["primitives"][0]
    mesh_node = next(i for i, nd in enumerate(doc["nodes"]) if "mesh" in nd)
    W, parent = worlds(doc)
    assert np.allclose(W[mesh_node], np.eye(4), atol=1e-6)
    v = view(doc, blob, prim["attributes"]["POSITION"]).astype(np.float64)
    J = view(doc, blob, prim["attributes"]["JOINTS_0"])
    Wt = view(doc, blob, prim["attributes"]["WEIGHTS_0"])
    tri = view(doc, blob, prim["indices"]).reshape(-1, 3)
    # One place per position, so the copies along UV seams keep the same weights.
    _, first, grp = np.unique(np.round(v / 1e-5).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    grp = grp.ravel()
    P = v[first]
    T = grp[tri]
    e = np.concatenate([T[:, [0, 1]], T[:, [1, 2]], T[:, [2, 0]]])
    adj = coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(len(P),) * 2).tocsr()
    adj = ((adj + adj.T) > 0).astype(np.float64)
    deg = np.maximum(np.asarray(adj.sum(1)).ravel(), 1)
    dense = np.zeros((len(P), len(names)))
    np.add.at(dense, (np.repeat(np.arange(len(P)), 4), J[first].astype(int).ravel()), Wt[first].ravel())
    moved = {}
    for side in ("r", "l"):
        sx = -1.0 if side == "r" else 1.0  # his right hand lies at -X
        q = P * np.array([sx, 1, 1])        # this hand mirrored to +X
        wrist = W[joints[bone["hand_" + side]]][:3, 3] * np.array([sx, 1, 1])
        hand = q[:, 0] > wrist[0] + 0.004
        top = dense.argmax(1)
        thumb = hand & np.isin(top, [bone["thumb_02_" + side], bone["thumb_03_" + side]])
        tip_x = q[hand & ~thumb, 0].max()
        # Where the mannequin's knuckles sit along its hand, on his shorter hand.
        mk = np.mean([W[joints[bone[f + "_01_" + side]]][0, 3] * sx for f in FINGERS])
        mt = np.mean([W[joints[bone[f + "_04_leaf_" + side]]][0, 3] * sx for f in FINGERS])
        knuckle = wrist[0] + (tip_x - wrist[0]) * (mk - wrist[0]) / (mt - wrist[0])
        fing = hand & ~thumb & (q[:, 0] > knuckle + 0.012)
        # Four fingers side by side across Z: index on the thumb's side.
        z = q[fing, 2]
        order = 1.0 if q[thumb, 2].mean() > z.mean() else -1.0
        centers = np.quantile(z, [0.875, 0.625, 0.375, 0.125]) if order > 0 else np.quantile(z, [0.125, 0.375, 0.625, 0.875])
        for _ in range(20):
            lab = np.abs(z[:, None] - centers[None]).argmin(1)
            centers = np.array([z[lab == k].mean() for k in range(4)])
        lines = {}
        for k, f in enumerate(FINGERS):
            pts = q[fing][lab == k]
            mid = pts.mean(0)
            d = np.linalg.svd(pts - mid)[2][0]
            d *= np.sign(d[0])
            u = (pts - mid) @ d
            tip = mid + d * u.max()
            base = mid + d * ((knuckle - mid[0]) / d[0])
            lines[f] = (base, tip)
        pts = q[thumb]
        mid = pts.mean(0)
        d = np.linalg.svd(pts - mid)[2][0]
        u = (pts - mid) @ d
        a, b = mid + d * u.min(), mid + d * u.max()
        if np.linalg.norm(a - wrist) > np.linalg.norm(b - wrist):
            a, b = b, a
        # The thumb's first joint is inside the palm, a third of the way back to the wrist.
        lines["thumb"] = (a + (wrist - a) * 0.35, b)
        # New joint places: the mannequin's proportions along each line.
        chain = {}
        for f, (base, tip) in lines.items():
            names_f = [f"{f}_0{i}_{side}" for i in (1, 2, 3)] + [f"{f}_04_leaf_{side}"]
            ref = np.array([W[joints[bone[n]]][:3, 3] for n in names_f])
            seg = np.linalg.norm(np.diff(ref, axis=0), axis=1)
            share = np.concatenate([[0], np.cumsum(seg) / seg.sum()])
            if f == "thumb":  # its line starts at thumb_01, already inside the palm
                pos = [base + (tip - base) * s for s in share]
            else:
                pos = [base + (tip - base) * s for s in share]
            chain[f] = (names_f, pos)
            for n, p in zip(names_f, pos):
                moved[n] = p * np.array([sx, 1, 1])
        # Weights: each hand vertex along its own finger, blended across the joints.
        idx = np.where(hand)[0]
        new = np.zeros((len(idx), len(names)))
        hb = bone["hand_" + side]
        for r, i in enumerate(idx):
            p = q[i]
            if thumb[i]:
                f = "thumb"
            else:
                best = None
                for f2, (base, tip) in lines.items():
                    if f2 == "thumb":
                        continue
                    d = tip - base
                    t = np.clip((p - base) @ d / (d @ d), 0, 1)
                    dist = np.linalg.norm(p - (base + d * t))
                    if best is None or dist < best[0]:
                        best = (dist, f2)
                f = best[1]
            nf, pos = chain[f]
            base, tip = pos[0], pos[-1]
            d = (tip - base) / np.linalg.norm(tip - base)
            u = (p - base) @ d
            cuts = [(pp - base) @ d for pp in pos]
            seq = [hb] + [bone[n] for n in nf[:3]]
            # Bones by span: hand before the first joint, then each finger bone to the next joint.
            edges = [-1e9] + cuts[:3] + [1e9]
            w = np.zeros(4)
            for k in range(4):
                lo, hi = edges[k], edges[k + 1]
                blend = 0.004 if k == 0 else 0.25 * (cuts[min(k, 3)] - cuts[k - 1]) if k > 0 else 0.004
                blend = max(0.003, min(0.006, blend))
                w[k] = np.clip((u - lo) / (2 * blend) + 0.5, 0, 1) * np.clip((hi - u) / (2 * blend) + 0.5, 0, 1)
            if not thumb[i] and not fing[i]:
                # The palm: the hand, easing into the fingers only at the knuckles.
                w[1:] *= np.clip((p[0] - knuckle) / 0.01 + 0.5, 0, 1)
                w[0] = max(w[0], 1e-6)
            w /= w.sum()
            for k in range(4):
                new[r, seq[k]] += w[k]
        # Near the wrist keep the arm's own blend.
        near = np.clip((q[idx, 0] - wrist[0] - 0.004) / 0.025, 0, 1)[:, None]
        new = new * near + dense[idx] * (1 - near)
        dense[idx] = new
        # Soften the webs between fused fingers a little.
        for _ in range(2):
            sm = (adj @ dense) / deg[:, None]
            dense[idx] = 0.6 * dense[idx] + 0.4 * sm[idx]
    # Four strongest influences, written back to every copy of each place.
    top = np.argsort(-dense, 1)[:, :4]
    tw = np.take_along_axis(dense, top, 1)
    tw[tw < 0.02] = 0
    tw /= tw.sum(1, keepdims=True)
    J[:] = top[grp].astype(J.dtype)
    Wt[:] = tw[grp].astype(Wt.dtype)
    # Joints: new translations in the parent's frame, then the bind matrices again.
    for n in sorted(moved, key=lambda n: (n.split("_")[0], n)):
        pass
    order = [n for n in names if n in moved]  # parents come before children in this skeleton
    for n in order:
        node = joints[bone[n]]
        Wp = W[parent[node]]
        loc = np.linalg.inv(Wp) @ np.append(moved[n], 1.0)
        doc["nodes"][node]["translation"] = [float(x) for x in loc[:3]]
        W, parent = worlds(doc)
    ibm = view(doc, blob, skin["inverseBindMatrices"])
    for k, node in enumerate(joints):
        ibm[k] = (np.linalg.inv(W[node]) @ W[mesh_node]).T.ravel().astype(np.float32)
    # No clip moves these joints (only the root and pelvis have position tracks).
    for an in doc.get("animations", []):
        for c in an["channels"]:
            if c["target"]["path"] == "translation":
                assert c["target"]["node"] not in [joints[bone[n]] for n in moved], an["name"]
    write(path, doc, blob)
    counts = np.bincount(top[grp][:, 0], minlength=len(names))
    print(path, "fingers:", {n: int(counts[bone[n]]) for n in names if n.endswith("_01_r")})


if __name__ == "__main__":
    for p in sys.argv[1:]:
        fix(p)
