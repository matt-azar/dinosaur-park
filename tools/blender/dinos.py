"""The dinosaur models: shapes, skeleton joints and hide painting.

Coordinates are game coordinates (x right, y up, z forward, metres). Each
species returns a Spec: the shapes (a lib.Model), the bone layout, build
budgets and a painter that turns baked maps into albedo and surface kind.
"""

import math

import numpy as np
from mathutils import Matrix, Vector

import lib
from lib import (M_CLAW, M_DARK, M_EYE, M_FEATHER, M_HIDE, M_HORN, M_JAW, M_NOSTRIL, M_PLATE, M_PUPIL, M_TONGUE,
                 M_TOOTH, catmull, ellipsoid, lerp, loft, smoothstep, spike, tube)

V = Vector


def frame(d, up):
    """A rotation taking local Z to direction d with local Y towards up."""
    z = V(d).normalized()
    x = V(up).cross(z).normalized()
    y = z.cross(x)
    return Matrix((x, y, z)).transposed()


class Spec:
    def __init__(self, model, bones, paint, voxel=0.03, faces=7000, jaw_faces=900, tex=2048, details=(0.03, 0.012), ray=0.2, rigid=()):
        self.model = model
        self.bones = bones
        self.paint = paint
        self.voxel = voxel
        self.faces = faces
        self.jaw_faces = jaw_faces
        self.tex = tex
        self.details = details
        self.ray = ray
        # Extra sculpted pieces that move whole with one bone: (group, bone,
        # faces, material id for painting).
        self.rigid = list(rigid)


# --- Shared parts ------------------------------------------------------------

def spine(key, steps=4, x=0.0):
    """Rings from [z, y, half_width, half_up, half_down, power, top]."""
    rings = [[V((x, r[1], r[0])), r[2], r[3], r[4] if len(r) > 4 else r[3], r[5] if len(r) > 5 else 2.0, r[6] if len(r) > 6 else 1.0] for r in key]
    return catmull(rings, steps)


def top_at(key, z):
    for a, b in zip(key, key[1:]):
        if a[0] <= z <= b[0]:
            f = (z - a[0]) / (b[0] - a[0])
            f = f * f * (3 - 2 * f)
            return a[1] + a[3] + (b[1] + b[3] - a[1] - a[3]) * f
    return key[0][1]


def _row(r):
    return list(r[1:5]) + [r[5] if len(r) > 5 else 2.0, r[6] if len(r) > 6 else 1.0]


def ring_at(key, z):
    """[y, half_width, half_up, half_down, power, top] of a spine key at z
    (eased between rows)."""
    for a, b in zip(key, key[1:]):
        if a[0] <= z <= b[0]:
            f = (z - a[0]) / (b[0] - a[0])
            f = f * f * (3 - 2 * f)
            ra, rb = _row(a), _row(b)
            return [x + (y - x) * f for x, y in zip(ra, rb)]
    return _row(key[0] if z < key[0][0] else key[-1])


def side_x(ring, dy):
    """How far out the surface of a ring lies dy above its centre."""
    y, w, up, dn, pw, top = ring
    e = 2.0 / pw
    s = min(1.0, abs(dy) / (up if dy >= 0 else dn))
    sa = s ** (1.0 / e)
    x = math.sqrt(max(0.0, 1.0 - sa * sa)) ** e * w
    return x * (1.0 + (top - 1.0) * s) if dy > 0 else x


def spine_bones(j):
    return [
        ("body", None, j["body"], j["n1"]),
        ("tail1", "body", j["t1"], j["t2"]),
        ("tail2", "tail1", j["t2"], j["t3"]),
        ("tail3", "tail2", j["t3"], j["t4"]),
        ("tail4", "tail3", j["t4"], j["tip"]),
        ("neck1", "body", j["n1"], j["n2"]),
        ("neck2", "neck1", j["n2"], j["head"]),
        ("head", "neck2", j["head"], j["snout"]),
        ("jaw", "head", j["jaw"], j["jaw_tip"]),
    ]


def leg(m, bones, kind, hip, knee, ankle, ball, r, toes, claw_mat=M_CLAW, mirror=True, muscle=1.0, wrinkly=0.0):
    """A leg on each side: a lofted limb from inside the body through knee
    and ankle to the foot, toes fused on, claws or nails as hard parts.
    r: radii at [hip, mid thigh, knee, mid shin, ankle, ball].
    toes: [(yaw, length, radius, claw length)]. muscle scales the thigh
    and calf masses; wrinkly (0..1) spreads skin creases up the leg."""
    for side in ("L", "R"):
        sx = 1.0 if side == "L" else -1.0
        h, kn, an, ba = (V((p[0] * sx, p[1], p[2])) for p in (hip, knee, ankle, ball))
        tag = (kind + "_" if kind else "") + side
        bones.append(("thigh_" + tag, "body", tuple(h), tuple(kn)))
        bones.append(("shin_" + tag, "thigh_" + tag, tuple(kn), tuple(an)))
        bones.append(("foot_" + tag, "shin_" + tag, tuple(an), tuple(ba + V((0, 0, 0.3)))))
        top = h + V((-sx * r[0] * 0.35, r[0] * 0.9, 0))
        sole = V((ba.x, 0.03, ba.z + 0.04))
        rings = [
            [top, r[0] * 0.8, r[0] * 0.8],
            [h, r[0], r[0] * 1.05, r[0] * 1.2],
            [h.lerp(kn, 0.5), r[1], r[1], r[1] * 1.15],
            [kn, r[2], r[2]],
            [kn.lerp(an, 0.5), r[3], r[3]],
            [an, r[4], r[4] * 1.1],
            [ba, r[5] * 1.05, r[5]],
            [sole, r[5] * 1.1, r[5] * 1.05],
            [sole + V((0, -0.025, 0)), r[5] * 0.9, r[5] * 0.85],
        ]
        m.add("body", loft(catmull(rings, 3), 18))
        # The ankle knob and the shin's tendon give the limb some anatomy.
        m.add("body", ellipsoid(an + V((0, 0.02, -r[4] * 0.3)), (r[4] * 0.95, r[4] * 1.2, r[4] * 1.1)))
        # Muscles: the thigh's front and back masses, and the calf bulging
        # behind the top of the shin, tapering into the ankle tendon.
        th = kn - h
        td = th.normalized()
        fwd = V((0, -td.z, td.y)) * -1.0
        if fwd.z < 0:
            fwd = -fwd
        tl = th.length
        m.add("body", ellipsoid(h.lerp(kn, 0.45) + fwd * r[1] * 0.35 + V((sx * r[1] * 0.12, 0, 0)), (r[1] * 0.72 * muscle, r[1] * 0.7 * muscle, tl * 0.4), frame(td, fwd)))
        m.add("body", ellipsoid(h.lerp(kn, 0.4) - fwd * r[1] * 0.4, (r[1] * 0.7 * muscle, r[1] * 0.65 * muscle, tl * 0.42), frame(td, fwd)))
        sh = an - kn
        sd = sh.normalized()
        post = V((0, -sd.z, sd.y))
        if post.z > 0:
            post = -post
        sl = sh.length
        m.add("body", ellipsoid(kn.lerp(an, 0.3) + post * r[3] * 0.5, (r[3] * 0.85 * muscle, r[3] * 0.8 * muscle, sl * 0.3), frame(sd, post)))
        m.add("body", tube([kn.lerp(an, 0.45) + post * r[3] * 0.55, kn.lerp(an, 0.75) + post * r[4] * 0.5, an + post * r[4] * 0.55], [r[3] * 0.45, r[4] * 0.4, r[4] * 0.3], 10))
        if side == "L":
            # Skin creases round the knee and ankle (more of them on the
            # pillar legs of the big plant-eaters).
            kd = (td + sd).normalized()
            m.fold(tuple(kn), (r[2] * 2.2, r[2] * 2.2 + wrinkly * sl * 0.4, r[2] * 2.2 + wrinkly * sl * 0.2), tuple(kd), r[2] * 0.3, r[2] * 0.07)
            m.fold(tuple(an), (r[4] * 2.4, r[4] * 2.6 + wrinkly * sl * 0.4, r[4] * 2.4), tuple(sd), r[4] * 0.32, r[4] * 0.08)
            m.fold(tuple(ba + V((0, r[5] * 0.4, 0))), (r[5] * 2.0, r[5] * 1.5, r[5] * 2.5), (0, 0, 1), r[5] * 0.28, r[5] * 0.06, facing=(0, 1, 0), face_min=-0.2)
        for yaw, ln, tr, cl in toes:
            yaw *= sx
            d = V((math.sin(yaw), 0, math.cos(yaw)))
            s = V((ba.x + d.x * r[5] * 0.45, tr * 0.9 + 0.012, ba.z + d.z * r[5] * 0.45))
            e = s + d * ln + V((0, -tr * 0.3, 0))
            pts = [s, s.lerp(e, 0.35) + V((0, tr * 0.25, 0)), s.lerp(e, 0.7) + V((0, tr * 0.1, 0)), e]
            m.add("body", tube(pts, [tr, tr * 0.85, tr * 0.8, tr * 0.62], 12))
            # Knuckle pads under each joint of the toe.
            if ln > tr * 2.5:
                for f in (0.38, 0.72):
                    p = s.lerp(e, f)
                    m.add("body", ellipsoid(p + V((0, -tr * 0.35, 0)), (tr * 0.85, tr * 0.6, tr * 0.7), bands=6, segs=10))
            if cl > 0:
                m.part(spike(e - d * tr * 0.4 + V((0, tr * 0.05, 0)), e + d * cl * 0.6, e + d * cl + V((0, -tr * 1.05, 0)), tr * 0.7), claw_mat, "foot_" + tag)


def eyes(m, pos, r, brow=1.0, pupil="slit"):
    """Eyeballs (a painted iris and a slit or round pupil) half hidden by
    lids in an almond opening, under a heavy brow. pos: the eyeball's centre
    (left)."""
    m.eyes.append((V(pos), r))
    for sx in (1.0, -1.0):
        c = V((pos[0] * sx, pos[1], pos[2]))
        o = V((sx, 0, 0))
        m.add("carve", ellipsoid(c + o * r * 0.3, (r * 1.15, r * 1.05, r * 1.5)))
        m.part(ellipsoid(c, (r, r, r * 1.05), bands=10, segs=14), M_EYE, "head")
        pr = (r * 0.1, r * 0.55, r * 0.14) if pupil == "slit" else (r * 0.1, r * 0.3, r * 0.32)
        m.part(ellipsoid(c + o * r * 0.93, pr, bands=6, segs=8), M_PUPIL, "head")
        front = c + o * r * 0.45 + V((0, -r * 0.05, r * 1.25))
        back = c + o * r * 0.45 + V((0, r * 0.05, -r * 1.3))
        # Upper lid, lower lid, and the brow ridge overhanging both.
        m.add("body", tube([front, c + o * r * 0.8 + V((0, r * 0.78, 0)), back], [r * 0.28, r * 0.34, r * 0.28], 10, caps=True))
        m.add("body", tube([front, c + o * r * 0.75 + V((0, -r * 0.85, 0)), back], [r * 0.26, r * 0.32, r * 0.26], 10, caps=True))
        if brow > 0:
            m.add("body", tube([c + o * r * 0.2 + V((0, r * 1.05, r * 1.9)), c + o * r * 0.8 + V((0, r * 1.2, 0)), c + o * r * 0.3 + V((0, r * 0.9, -r * 1.9))],
                               [r * 0.4 * brow, r * 0.55 * brow, r * 0.4 * brow], 10))


def teeth(m, row, size, down, bone):
    """row: root positions on the left; size: a length, or one per tooth."""
    for i, t in enumerate(row):
        sz = size[i] if isinstance(size, (list, tuple)) else size
        for sx in (1.0, -1.0):
            b = V((t[0] * sx, t[1], t[2]))
            # Slightly uneven: each tooth leans a little its own way.
            lean = 0.15 * math.sin(i * 2.3 + sx)
            tip = b + V((-sx * 0.012, -sz if down else sz, sz * (0.25 + lean)))
            m.part(spike(b, b.lerp(tip, 0.5) + V((0, 0, sz * 0.12)), tip, sz * 0.3, segs=7), M_TOOTH, bone)


def tongue(m, jaw_key):
    a, b = jaw_key[0], jaw_key[-2]
    ta = V((0, a[1] + a[3] * 0.5, a[0] + 0.1))
    tb = V((0, b[1] + b[3] * 0.4, a[0] + (b[0] - a[0]) * 0.75))
    tw = a[2] * 0.55
    m.part(loft(catmull([[ta, tw, tw * 0.3], [ta.lerp(tb, 0.6), tw * 0.85, tw * 0.28], [tb, tw * 0.4, tw * 0.2], [tb + V((0, 0, 0.05)), 0.0, 0.0]], 3), 12), M_TONGUE, "jaw")


def nostrils(m, pos, r):
    for sx in (1.0, -1.0):
        m.add("carve", ellipsoid(V((pos[0] * sx, pos[1], pos[2])), r))


def ridge(m, key, z0, z1, n, size):
    """A row of low bumps along the middle of the back."""
    for k in range(n):
        z = z0 + (z1 - z0) * k / (n - 1)
        y = top_at(key, z)
        s = size * (0.6 + 0.4 * math.sin(math.pi * k / (n - 1)))
        m.add("body", ellipsoid(V((0, y - s * 0.35, z)), (s * 0.6, s, s * 1.3), bands=6, segs=10))


# --- Painting -----------------------------------------------------------------

def C(c):
    return np.array(c[:3], np.float32)


def coat(maps, back, side, belly, line=-0.15, soft=0.3, back_at=0.45):
    """Countershading: a dark back, the flank colour and a pale belly, the
    boundaries wavering with the noise as on a real hide."""
    N, nz = maps["nrm"], maps["noise"]
    up = N[..., 1] + (nz[..., 0] - 0.5) * 0.55 + (nz[..., 1] - 0.5) * 0.3
    c = lerp(C(belly), C(side), smoothstep(line - soft, line + soft * 0.4, up))
    return lerp(c, C(back), smoothstep(back_at, back_at + 0.45, up))


def dorsal(maps, lo=-0.35, hi=0.15):
    """1 on the back and flanks, 0 on the belly (wavering)."""
    return smoothstep(lo, hi, maps["nrm"][..., 1] + (maps["noise"][..., 0] - 0.5) * 0.5)


def bands(maps, f, warp=2.5, width=0.5, slant=0.5, phase=0.0):
    """Bars across the body every 2 pi / f metres (warped by the noise)."""
    P, nz = maps["pos"], maps["noise"]
    s = np.sin(P[..., 2] * f + (nz[..., 0] - 0.5) * warp + (nz[..., 1] - 0.5) * warp * 0.4 + P[..., 1] * slant + phase)
    return smoothstep(1.0 - 2.0 * width, 1.0 - 2.0 * width + 0.35, s)


def blotches(maps, amount=0.5, edge=0.05):
    """Large irregular patches from the broad noise and the big cells."""
    nz = maps["noise"]
    v = nz[..., 0] * 0.7 + (1.0 - nz[..., 2]) * 0.3 + (nz[..., 1] - 0.5) * 0.25
    t = 0.75 - amount * 0.35
    return smoothstep(t, t + edge, v)


def spots(maps, size=0.12, amount=0.6):
    """Round spots on small cells, only on some of them."""
    n2 = maps["noise2"]
    gate = smoothstep(1.0 - amount - 0.05, 1.0 - amount + 0.05, maps["noise"][..., 1] * 0.6 + n2[..., 2] * 0.4 + 0.2)
    return smoothstep(size + 0.06, size, n2[..., 1]) * gate


def speckle(maps, amount=0.15):
    n2 = maps["noise2"]
    return smoothstep(1.0 - amount, 1.0 - amount + 0.06, n2[..., 0] * 0.75 + n2[..., 2] * 0.35)


def skin_detail(maps, c, cell=0.1, cavity=0.35, dust=(0.55, 0.47, 0.36), dust_h=0.45, dust_amount=0.45):
    """What makes a painted hide read as skin: each small scale a slightly
    different shade, creases darker and ridges lighter (from the sculpt's
    cavity), mottling, and dust on the feet."""
    P, nz, n2 = maps["pos"], maps["noise"], maps["noise2"]
    c = c * (1.0 - cell + 2.0 * cell * n2[..., 2])[..., None]
    c = c * (0.93 + 0.14 * nz[..., 1])[..., None]
    cav = maps["cavity"]
    sel = maps["mask"] & (maps["id"] == M_HIDE)
    if sel.any():
        mid = float(np.median(cav[sel]))
        spread = max(1e-4, float(np.percentile(np.abs(cav[sel] - mid), 90)))
        k = np.clip((cav - mid) / spread, -1.5, 1.5)
        c = c * (1.0 + cavity * 0.3 * k)[..., None]
    d = smoothstep(dust_h, 0.02, P[..., 1] + (nz[..., 1] - 0.5) * 0.25) * dust_amount
    return lerp(c, C(dust), d)


def along(maps, m, mat, sel):
    """For the pixels sel of a hard part, 0 at its base to 1 at its tip."""
    segs = [(b, t) for mm, b, t in m.axes if mm == mat]
    P = maps["pos"][sel]
    if not segs:
        return np.zeros(len(P), np.float32)
    B = np.array([tuple(b) for b, _t in segs], np.float32)
    D = np.array([tuple(t - b) for b, t in segs], np.float32)
    best = np.full(len(P), 1e9, np.float32)
    out = np.zeros(len(P), np.float32)
    for k in range(len(segs)):
        q = P - B[k]
        s = np.clip((q @ D[k]) / max(1e-8, float(D[k] @ D[k])), 0.0, 1.0)
        dist = np.linalg.norm(q - s[:, None] * D[k][None, :], axis=1)
        better = dist < best
        best = np.where(better, dist, best)
        out = np.where(better, s, out)
    return out


def shade_parts(maps, m, c, kind, mat, base, tip, k=0.6, power=1.0, bars=None):
    """Hard parts shaded from base to tip; bars = (count, colour) paints
    dark bars across (for feathers)."""
    sel = maps["id"] == mat
    if not sel.any():
        return
    t = along(maps, m, mat, sel) ** power
    col = lerp(C(base), C(tip), t)
    if bars is not None:
        n, bc = bars
        b = smoothstep(0.35, 0.65, np.sin(t * math.pi * 2.0 * n + maps["noise"][..., 0][sel] * 3.0))
        col = lerp(col, C(bc), b * smoothstep(0.1, 0.3, t) * 0.8)
    col = col * (0.92 + 0.16 * maps["noise2"][..., 0][sel])[:, None]
    c[sel] = col
    kind[sel] = k


def paint_eyes(maps, m, c, kind, iris, rim=(0.08, 0.06, 0.04), flecks=1.25):
    """An iris lighter round the pupil, streaked, with a dark rim."""
    sel = maps["id"] == M_EYE
    if not sel.any() or not m.eyes:
        return
    ec, r = m.eyes[0]
    P = maps["pos"][sel]
    dy = P[:, 1] - ec.y
    dz = P[:, 2] - ec.z
    rho = np.sqrt(dy * dy + dz * dz) / r
    ang = np.arctan2(dy, dz)
    col = lerp(C(iris) * flecks, C(iris) * 0.7, smoothstep(0.15, 0.75, rho))
    col = col * (0.85 + 0.3 * smoothstep(-0.4, 0.6, np.sin(ang * 13.0 + maps["noise"][..., 0][sel] * 6.0)))[:, None]
    col = lerp(col, C(rim), smoothstep(0.68, 0.9, rho))
    # The eye's back half is never seen; keep it dark so no seam shows.
    col = lerp(col, C(rim), (np.abs(P[:, 0]) < abs(ec.x) - r * 0.2).astype(np.float32))
    c[sel] = np.clip(col, 0, 1)
    kind[sel] = 0.0


def parts(maps, m, c, kind, iris, claw=((0.1, 0.09, 0.08), (0.4, 0.36, 0.3)), tooth=((0.6, 0.5, 0.36), (0.95, 0.92, 0.84)),
          tongue=(0.7, 0.34, 0.34), horn=None):
    """Teeth (stained at the root), claws, horns, eyes, pupils, tongue."""
    shade_parts(maps, m, c, kind, M_TOOTH, tooth[0], tooth[1], power=0.6)
    shade_parts(maps, m, c, kind, M_CLAW, claw[0], claw[1], power=1.5)
    if horn is not None:
        shade_parts(maps, m, c, kind, M_HORN, horn[0], horn[1], power=1.0)
    paint_eyes(maps, m, c, kind, iris)
    finish(maps, c, kind, [(M_PUPIL, (0.02, 0.02, 0.02), 0.0), (M_TONGUE, tongue, 0.25)])


def body_folds(m, j, key, neck=1.0, belly=1.0, tail=1.0, gular=0.0):
    """Skin creases shared by every species: round the neck, transverse
    scutes under the chest and belly, folds at the base of the tail, and
    (gular) a pleated throat under the jaws."""
    n1, n2, hd = V(j["n1"]), V(j["n2"]), V(j["head"])
    if neck > 0:
        for a, b in ((n1, n2), (n2, hd)):
            mid = a.lerp(b, 0.5)
            ax = (b - a).normalized()
            rr = ring_at(key, mid.z)
            rad = max(rr[1], rr[2], rr[3])
            m.fold((0, mid.y, mid.z), (rad * 1.4, rad * 1.2 + abs(b.y - a.y) * 0.6, rad * 1.2 + abs(b.z - a.z) * 0.6), tuple(ax),
                   rad * 0.22, rad * 0.045 * neck)
    if belly > 0:
        b0 = V(j["body"])
        rr = ring_at(key, b0.z + 0.3)
        m.fold((0, rr[0] - rr[3] * 0.75, b0.z + 0.3), (rr[1] * 1.1, rr[3] * 0.6, abs(n1.z - b0.z) * 1.4 + rr[1]), (0, 0, 1),
               rr[3] * 0.11, rr[3] * 0.022 * belly, facing=(0, -1, 0), face_min=0.35, warp=0.3)
    if tail > 0:
        t1, t2 = V(j["t1"]), V(j["t2"])
        rr = ring_at(key, t1.z)
        m.fold((0, t1.y, t1.z), (rr[1] * 1.3, max(rr[2], rr[3]) * 1.3, abs(t2.z - t1.z) * 0.9), (0, 0, 1),
               rr[1] * 0.2, rr[1] * 0.035 * tail)
    if gular > 0:
        jw, jt = V(j["jaw"]), V(j["jaw_tip"])
        m.fold((0, jw.y - 0.15 * gular, jw.z + (jt.z - jw.z) * 0.15), (0.3 * gular, 0.22 * gular, (jt.z - jw.z) * 0.5), (0, 0.3, 1),
               0.05 * gular, 0.012 * gular, facing=(0, -1, 0), face_min=0.2)


def finish(maps, c, kind, colours):
    """Fills in the non-hide parts by material id; returns rgb, kind."""
    ids = maps["id"]
    for mid, col, k in colours:
        sel = ids == mid
        c[sel] = C(col)
        kind[sel] = k
    # Shade the eye: a darker rim and a lighter centre round the pupil.
    return c, kind


def base_kind(maps):
    ids = maps["id"]
    kind = np.ones(ids.shape, np.float32)
    return kind


def mouth(maps, c, kind, head_z, max_y=99.0, min_y=-99.0, where=True):
    """The inside of the mouth: the skull's underside and the jaw's top."""
    P, N, ids = maps["pos"], maps["nrm"], maps["id"]
    col = C((0.62, 0.27, 0.27))
    sel = ((ids == M_HIDE) & (P[..., 2] > head_z) & (N[..., 1] < -0.55) & (P[..., 1] < max_y) & (P[..., 1] > min_y)) | ((ids == M_JAW) & (N[..., 1] > 0.5))
    sel = sel & where
    c[sel] = col
    kind[sel] = 0.25


# --- Species ------------------------------------------------------------------

def theropod(raptor=False):
    m = lib.Model("raptor" if raptor else "theropod")
    w = 0.78 if raptor else 1.0
    hw = 0.82 if raptor else 1.0
    long = 0.13 if raptor else 0.0
    j = {
        "body": (0, 2.95, 0.0), "t1": (0, 2.98, -1.1), "t2": (0, 2.85, -2.4),
        "t3": (0, 2.68, -3.8), "t4": (0, 2.5, -5.2), "tip": (0, 2.3, -6.9),
        "n1": (0, 3.1, 1.25), "n2": (0, 3.55, 1.75), "head": (0, 4.02, 2.2),
        "snout": (0, 3.96, 3.36 + long), "jaw": (0, 3.86, 2.22), "jaw_tip": (0, 3.83, 3.3 + long),
    }
    bones = spine_bones(j)
    key = [
        [-6.9, 2.28, 0.025, 0.025, 0.025],
        [-6.0, 2.4, 0.1 * w, 0.13 * w, 0.13 * w],
        [-4.8, 2.58, 0.2 * w, 0.27 * w, 0.28 * w],
        [-3.5, 2.76, 0.33 * w, 0.43 * w, 0.46 * w],
        [-2.2, 2.92, 0.5 * w, 0.58 * w, 0.7 * w],
        [-1.0, 3.02, 0.64 * w, 0.72 * w, 0.92 * w],
        [0.1, 3.0, 0.68 * w, 0.72 * w, 1.12 * w],
        [0.9, 3.0, 0.6 * w, 0.64 * w, 1.05 * w],
        [1.4, 3.15, 0.47 * w, 0.52 * w, 0.75 * w],
        [1.75, 3.5, 0.37 * w, 0.42 * w, 0.52 * w],
        [2.05, 3.82, 0.34 * w, 0.38 * w, 0.44 * w],
        [2.3, 3.98, 0.32 * w, 0.36 * w, 0.4 * w],
    ]
    m.add("body", loft(spine(key, 4), 24))
    # The head: a short, deep skull (about 1.15 m on a 10 m animal) with
    # steep sides, a narrow top, wide cheeks behind the eyes and a blunt
    # snout. The upper lip overhangs the lower jaw, which is a little
    # narrower and fits up inside it; the teeth show only their tips.
    hh = 0.9 if raptor else 1.0

    def zl(z):
        return z + long * max(0.0, z - 2.35)

    skull = [
        [2.1, 4.06, 0.26 * hw, 0.24 * hh, 0.2 * hh, 2.4, 0.7],
        [2.32, 4.05, 0.345 * hw, 0.27 * hh, 0.22 * hh, 2.8, 0.5],
        [2.58, 4.02, 0.3 * hw, 0.26 * hh, 0.21 * hh, 2.9, 0.42],
        [2.85, 3.98, 0.215 * hw, 0.235 * hh, 0.18 * hh, 2.9, 0.45],
        [3.1, 3.95, 0.165 * hw, 0.2 * hh, 0.15 * hh, 2.8, 0.55],
        [3.27, 3.93, 0.125 * hw, 0.15 * hh, 0.12 * hh, 2.6, 0.65],
        [3.34, 3.92, 0.07 * hw, 0.08 * hh, 0.065 * hh, 2.2],
        [3.365, 3.92, 0.0, 0.0, 0.0],
    ]
    skull = [[zl(r[0])] + r[1:] for r in skull]
    m.add("body", loft(spine(skull, 4), 28))

    def lip(z):
        """The mouth line: (height, how far out) where the lip overhangs the jaw."""
        r = ring_at(skull, z)
        dy = -0.79 * r[3]
        return r[0] + dy, side_x(r, dy)

    jaw = []
    for z, dn, k in [(2.18, 0.15, 0.9), (2.42, 0.17, 0.93), (2.72, 0.13, 0.93), (2.98, 0.1, 0.93), (3.18, 0.09, 0.93), (3.28, 0.055, 0.8), (3.31, 0.0, 0.0)]:
        ly, lx = lip(zl(z))
        jaw.append([zl(z), ly - 0.012, lx * k, 0.07 * (k > 0), dn * hh, 2.6])
    m.add("jaw", loft(spine(jaw, 4), 20))
    tongue(m, jaw)
    for sx in (1.0, -1.0):
        # Jaw muscle bulging behind the eye, over the jaw joint.
        m.add("body", ellipsoid(V((sx * 0.23 * hw, 4.0, 2.26)), (0.1 * hw, 0.16 * hh, 0.17), (0.25, 0, 0)))
        # Rough nasal ridges along the top of the snout.
        pts = [V((sx * 0.075 * hw, 0, zl(z))) for z in (2.62, 2.9, 3.12, 3.27)]
        for p in pts:
            r = ring_at(skull, p.z)
            p.y = r[0] + r[2] - 0.012
        m.add("body", tube(pts, [0.04, 0.035, 0.03, 0.02], 10))
        for k in range(5):
            p = pts[0].lerp(pts[2], k / 4)
            m.add("body", ellipsoid(p + V((sx * 0.01, 0.025, 0)), (0.025, 0.02, 0.03), bands=5, segs=8))
        # Low crests in front of and above the eyes.
        r = ring_at(skull, zl(2.55))
        cy = r[0] + r[2] * 0.85
        cx = side_x(r, r[2] * 0.85) * sx
        if not raptor:
            # Allosaurus' lacrimal horns: a blunt, triangular boss in
            # front of each eye.
            m.add("body", tube([V((cx * 0.92, cy - 0.03, 2.74)), V((cx * 0.97, cy + 0.07, 2.62)), V((cx * 0.97, cy + 0.12, 2.54)), V((cx * 0.95, cy + 0.04, 2.44)), V((cx * 0.9, cy - 0.02, 2.38))],
                               [0.025, 0.055, 0.06, 0.045, 0.02], 10, flat=0.55))
        # A shallow hollow in front of the eye (the antorbital opening) and the nostril.
        z = zl(2.84)
        r = ring_at(skull, z)
        m.add("carve", ellipsoid(V((sx * (side_x(r, 0.02) + 0.035), r[0] + 0.02, z)), (0.06, 0.07 * hh, 0.15)))
        z = zl(3.22)
        r = ring_at(skull, z)
        m.add("carve", ellipsoid(V((sx * (side_x(r, r[2] * 0.3) + 0.012), r[0] + r[2] * 0.3, z)), (0.028, 0.02, 0.045)))
        # Neck muscles running down into the shoulders, and a throat fold.
        m.add("body", tube([V((sx * 0.16 * w, 3.85, 2.05)), V((sx * 0.24 * w, 3.45, 1.75)), V((sx * 0.3 * w, 3.0, 1.2))], [0.2 * w, 0.24 * w, 0.26 * w], 12))
    r = ring_at(skull, 2.45)
    ey = r[0] + r[2] * 0.32
    eyes(m, (side_x(r, r[2] * 0.32) - 0.025, ey, 2.45), 0.052, brow=1.0 if not raptor else 0.7, pupil="round" if raptor else "slit")
    # Teeth: upper roots tucked under the lip, outside the lower jaw.
    upper, lower, usz, lsz = [], [], [], []
    n = 12 if raptor else 11
    base = 0.07 if not raptor else 0.055
    for k in range(n):
        f = k / (n - 1)
        z = zl(2.5 + (3.25 - 2.5) * f)
        ly, lx = lip(z)
        upper.append(V((lx * 0.95, ly + 0.035, z)))
        usz.append(base * (0.75 + 0.5 * math.sin(math.pi * (0.25 + 0.6 * f))) * (1.0 - 0.15 * (k % 3 == 1)))
        lower.append(V((lx * 0.72, ly - 0.01, z - 0.02)))
        lsz.append(usz[-1] * 0.8)
    teeth(m, upper, usz, True, "head")
    teeth(m, lower, lsz, False, "jaw")
    lip_z = np.array([zl(z) for z in np.linspace(2.2, 3.35, 24)])
    lip_y = np.array([lip(z)[0] for z in lip_z])
    lip_x = np.array([lip(z)[1] for z in lip_z])
    # Body anatomy: chest, hip muscles, a ridge of scutes down the back.
    m.add("body", ellipsoid(V((0, 2.25, 0.85)), (0.46 * w, 0.5, 0.62)))
    for sx in (1.0, -1.0):
        # Thigh: a great muscle mass from the hip down towards the knee.
        m.add("body", ellipsoid(V((sx * 0.55 * w, 2.45, 0.12)), (0.4 * w, 0.85, 0.66), (-0.42, 0, sx * 0.08)))
        # Tail-base muscle running back from the thigh.
        m.add("body", ellipsoid(V((sx * 0.3 * w, 2.75, -1.6)), (0.3 * w, 0.42, 1.2), (0.08, 0, 0)))
        # Shoulder.
        m.add("body", ellipsoid(V((sx * 0.4 * w, 2.85, 1.15)), (0.22 * w, 0.3, 0.32)))
    ridge(m, key, -5.8, 1.9, 22, 0.07 * w)
    body_folds(m, j, key, neck=1.0, belly=1.0, tail=1.0, gular=0.8 * hw)
    # Arms, longer on raptors, with three clawed fingers.
    for sx in (1.0, -1.0):
        side = "L" if sx > 0 else "R"
        sh = V((sx * 0.42 * w, 2.8, 1.3))
        el = V((sx * 0.52 * w, 2.4, 1.5 if not raptor else 1.1))
        wr = V((sx * 0.48 * w, 2.12, 1.92 if not raptor else 1.75))
        bones.append(("arm_" + side, "body", tuple(sh), tuple(el)))
        bones.append(("forearm_" + side, "arm_" + side, tuple(el), tuple(wr)))
        m.add("body", tube([sh + V((-sx * 0.05, 0.05, 0)), sh, sh.lerp(el, 0.5), el, el.lerp(wr, 0.5), wr], [0.2 * w, 0.17 * w, 0.13 * w, 0.1 * w, 0.085 * w, 0.075 * w], 14, steps=2))
        fl = 0.22 if not raptor else 0.32
        for k in range(3):
            spread = (k - 1) * 0.25
            d = V((math.sin(spread) * sx * 0.5, -0.55, 0.8)).normalized()
            fe = wr + d * fl
            m.add("body", tube([wr, wr.lerp(fe, 0.5) + V((0, 0.02, 0)), fe], [0.05, 0.04, 0.032], 10))
            m.part(spike(fe - d * 0.02, fe + d * 0.09, fe + d * 0.16 + V((0, -0.09, 0)), 0.035), M_CLAW, "forearm_" + side)
        if raptor:
            # A fan of long feathers along the forearm.
            for k in range(7):
                t = k / 6
                root = el.lerp(wr, t) + V((sx * 0.03, 0.02, 0))
                d = V((sx * 0.08, -1.0, -0.55 + 0.4 * t)).normalized()
                ln = 0.38 + 0.12 * math.sin(math.pi * t)
                c = root + d * ln * 0.5
                m.part(ellipsoid(c, (0.012, 0.07, ln * 0.5), frame(d, (0, 0, 1)), bands=6, segs=8) + ((root, root + d * ln),), M_FEATHER, "forearm_" + side)
    toes = [(-0.3, 0.42, 0.075, 0.16), (0.0, 0.52, 0.08, 0.17), (0.3, 0.42, 0.075, 0.16), (math.pi * 0.85, 0.16, 0.05, 0.07)]
    if raptor:
        toes = [(-0.08, 0.5, 0.07, 0.14), (0.22, 0.44, 0.065, 0.12), (math.pi * 0.85, 0.14, 0.045, 0.06)]
    leg(m, bones, "", (0.55 * w, 2.85, -0.15), (0.66 * w, 1.72, 0.5), (0.62 * w, 0.52, -0.32), (0.62 * w, 0.1, 0.12),
        [0.62 * w, 0.5 * w, 0.28 * w, 0.21 * w, 0.14 * w, 0.16 * w], toes, muscle=0.8)
    if raptor:
        for sx in (1.0, -1.0):
            tag = "foot_" + ("L" if sx > 0 else "R")
            s = V((sx * (0.62 * w - 0.08), 0.1, 0.15))
            kn = s + V((0, 0.17, 0.12))
            m.add("body", tube([s, kn], [0.065, 0.055], 10))
            m.part(spike(kn, kn + V((0, 0.16, 0.14)), kn + V((0, -0.02, 0.33)), 0.055), M_CLAW, tag)
        # Feathers: a crest on the head and a fan at the tail tip.
        for k in range(6):
            t = k / 5
            root = V((0, 4.25 - 0.12 * t, 2.4 - 0.4 * t))
            d = V((0, 0.4 - 0.15 * t, -0.92)).normalized()
            ln = 0.22 + 0.1 * math.sin(math.pi * t)
            m.part(ellipsoid(root + d * ln * 0.5, (0.01, 0.028, ln * 0.5), frame(d, (0, 0, 1)), bands=6, segs=8) + ((root, root + d * ln),), M_FEATHER, "head")
        # Quills: a mane down the neck and back, thinning along the tail.
        def quill_bone(z):
            for bz, bn in [(1.75, "neck2"), (1.25, "neck1"), (-1.1, "body"), (-2.4, "tail1"), (-3.8, "tail2")]:
                if z > bz:
                    return bn
            return "tail3"
        z = 2.05
        k = 0
        while z > -4.6:
            ty = top_at(key, z)
            f = smoothstep(-4.6, -1.0, z) * 0.6 + 0.4
            ln = (0.2 + 0.1 * math.sin(k * 1.7)) * f
            rows = (0.0, 1.0, -1.0) if z > -1.6 else (0.0,)
            for sx in rows:
                rr = ring_at(key, z)
                off = side_x(rr, rr[2] * 0.7) * 0.55 * sx
                root = V((off, ty - 0.03 - abs(sx) * rr[2] * 0.12, z))
                d = V((sx * 0.35, 0.28, -1.0)).normalized()
                upv = V((sx * 0.6, 1.0, 0.0))
                m.part(ellipsoid(root + d * ln * 0.5, (0.032 * f, 0.008, ln * 0.5), frame(d, upv), bands=4, segs=6) + ((root, root + d * ln),), M_FEATHER, quill_bone(z))
            z -= 0.21
            k += 1
        for k in range(9):
            a = (k - 4) / 4 * 0.9
            root = V((0, 2.32, -6.1 - 0.12 * abs(k - 4)))
            d = V((math.sin(a), -0.02, -math.cos(a)))
            ln = 0.75 - 0.08 * abs(k - 4)
            m.part(ellipsoid(root + d * ln * 0.5, (0.09, 0.012, ln * 0.5), frame(d, (0, 1, 0)), bands=6, segs=8) + ((root, root + d * ln),), M_FEATHER, "tail4")

    lac = V((abs(cx), cy + 0.07, 2.56))

    def paint(maps):
        P, nz = maps["pos"], maps["noise"]
        up = dorsal(maps)
        if raptor:
            # Umber back, warm grey-brown flanks, cream throat and belly; a
            # rufous wash over the head and neck, pale bars down the tail
            # and dark freckles on the flanks.
            c = coat(maps, (0.2, 0.18, 0.17), (0.42, 0.35, 0.27), (0.86, 0.8, 0.68))
            c = lerp(c, C((0.5, 0.29, 0.17)), smoothstep(0.9, 2.1, P[..., 2]) * up * 0.55)
            tb = bands(maps, 5.0, warp=1.5, width=0.3) * smoothstep(-2.2, -3.2, P[..., 2]) * up
            c = lerp(c, C((0.76, 0.7, 0.58)), tb * 0.75)
            c = lerp(c, C((0.14, 0.12, 0.11)), spots(maps, 0.1, 0.4) * up * smoothstep(1.8, 0.3, np.abs(P[..., 2] + 0.3)) * 0.65)
            # A dark stripe through the eye.
            d = np.abs(P[..., 1] - ey + (P[..., 2] - 2.45) * 0.15)
            ends = smoothstep(2.15, 2.3, P[..., 2]) * smoothstep(3.0, 2.75, P[..., 2])
            mask = smoothstep(0.06, 0.03, d + (nz[..., 0] - 0.5) * 0.03) * ends * (np.abs(P[..., 0]) > 0.05)
            c = c * (1.0 - 0.6 * mask)[..., None]
        else:
            # Ochre-tan with an olive-brown back, dark saddles over the
            # back that break up into blotches down the flanks, a scatter of
            # dark spots, and a rusty flush on the horns over the eyes.
            c = coat(maps, (0.27, 0.23, 0.15), (0.6, 0.45, 0.27), (0.86, 0.78, 0.6), back_at=0.2)
            saddle = bands(maps, 3.4, warp=3.0, width=0.3, slant=0.8) * up
            broken = saddle * (0.45 + 0.55 * smoothstep(0.35, 0.65, nz[..., 1] + maps["nrm"][..., 1] * 0.45))
            c = lerp(c, C((0.21, 0.16, 0.1)), broken * 0.85 * smoothstep(2.2, 1.6, P[..., 2]))
            c = lerp(c, C((0.24, 0.18, 0.11)), spots(maps, 0.1, 0.45) * smoothstep(0.7, 0.0, maps["nrm"][..., 1]) * up * 0.7)
            ld = np.sqrt((np.abs(P[..., 0]) - lac.x) ** 2 + (P[..., 1] - lac.y) ** 2 + ((P[..., 2] - lac.z) * 0.6) ** 2)
            c = lerp(c, C((0.62, 0.28, 0.15)), smoothstep(0.16, 0.05, ld) * 0.8)
        c = skin_detail(maps, c)
        kind = base_kind(maps)
        # Lips: a band of pale scales along the mouth line, top and bottom.
        ly = np.interp(P[..., 2], lip_z, lip_y)
        on = smoothstep(2.32, 2.5, P[..., 2]) * (P[..., 2] < lip_z[-1] - 0.02) * (np.abs(P[..., 0]) > 0.04)
        band = smoothstep(0.045, 0.015, np.abs(P[..., 1] - ly)) * on
        c = lerp(c, C((0.8, 0.72, 0.58)) if not raptor else C((0.85, 0.8, 0.7)), band * 0.6)
        # A darker mask round the eye.
        ed = np.sqrt((np.abs(P[..., 0]) - 0.2) ** 2 + (P[..., 1] - ey) ** 2 + ((P[..., 2] - 2.45) * 0.7) ** 2)
        c = c * (1.0 - 0.35 * smoothstep(0.1, 0.04, ed))[..., None]
        # Inside the mouth: only what the lips cover when it is shut.
        inner = (np.abs(P[..., 0]) < np.interp(P[..., 2], lip_z, lip_x) * 0.8) & (P[..., 1] > ly - 0.06) & (P[..., 2] < lip_z[-1] - 0.07)
        mouth(maps, c, kind, 2.2, min_y=float(lip_y.min()) - 0.06, where=inner)
        parts(maps, m, c, kind, (0.86, 0.56, 0.14) if not raptor else (0.8, 0.7, 0.22))
        if raptor:
            shade_parts(maps, m, c, kind, M_FEATHER, (0.2, 0.17, 0.15), (0.78, 0.72, 0.6), power=1.6, bars=(3, (0.12, 0.1, 0.09)))
        return c, kind

    return Spec(m, bones, paint, voxel=0.025 if not raptor else 0.022, faces=8000, jaw_faces=900)


# --- Shared head and body helpers -------------------------------------------

def jaw_under(skull, rows, k=0.92, up=0.07, lip_at=0.79):
    """A lower jaw fitted under a skull key: the upper lip overhangs it.
    rows: [(z, depth below the lip)]. Returns the jaw key and lip(z) ->
    (height, how far out) of the mouth line."""
    def lip(z):
        r = ring_at(skull, z)
        dy = -lip_at * r[3]
        return r[0] + dy, side_x(r, dy)
    jaw = []
    for i, (z, dn) in enumerate(rows):
        ly, lx = lip(z)
        last = i == len(rows) - 1
        kk = 0.0 if last else (k * 0.85 if i == len(rows) - 2 else k)
        jaw.append([z, ly - 0.012, lx * kk, 0.0 if last else up, 0.0 if last else dn, 2.6])
    return jaw, lip


def eye_at(skull, z, up=0.32, sink=0.025):
    """The eyeball centre on a skull's side at z, `up` of the way to the top."""
    r = ring_at(skull, z)
    return (side_x(r, r[2] * up) - sink, r[0] + r[2] * up, z)


def top_y(key):
    """Arrays (z, top height) along a spine key, for painting."""
    zs = np.array([r[0] for r in key], np.float32)
    return zs, np.array([r[1] + r[3] for r in key], np.float32)


def flanks(m, key, w, hips, shoulders, sx_list=(1.0, -1.0)):
    """Muscle masses over the hips and shoulders: (centre, radii)."""
    for sx in sx_list:
        for c, r in hips + shoulders:
            m.add("body", ellipsoid(V((sx * c[0], c[1], c[2])), r))


def plate(base, h, ln, lean, th=0.035, n=7):
    """A flat, rounded-diamond plate rising from base: h tall, ln long,
    leaning by the vector lean per metre of height."""
    rings = []
    for k in range(n + 1):
        t = k / n
        c = base + V((0, h * t, 0)) + lean * (h * t)
        half = ln * 0.5 * math.sin(math.pi * min(1.0, 0.15 + t * 0.85)) ** 0.55 * (1.0 - 0.2 * t)
        rings.append([c, th * (1.0 - 0.7 * t), half, half, 2.0])
    rings[-1][1:4] = [0.0, 0.0, 0.0]
    return loft(catmull(rings, 2), 12)


def mouth_lips(maps, c, kind, z0, z1, lip):
    """Paints the inside of the mouth from z0 to z1: only what the lips
    cover when it is shut (no red line along the mouth)."""
    lz = np.linspace(z0, z1, 32)
    ly = np.array([lip(z)[0] for z in lz])
    lx = np.array([lip(z)[1] for z in lz])
    P = maps["pos"]
    y = np.interp(P[..., 2], lz, ly)
    inner = (np.abs(P[..., 0]) < np.interp(P[..., 2], lz, lx) * 0.8) & (P[..., 1] > y - 0.06) & (P[..., 2] > z0) & (P[..., 2] < z1 - 0.07)
    mouth(maps, c, kind, z0, min_y=float(ly.min()) - 0.06, where=inner)


# --- Hadrosaur ---------------------------------------------------------------

def hadrosaur():
    m = lib.Model("hadrosaur")
    j = {
        "body": (0, 2.75, 0.0), "t1": (0, 2.82, -1.3), "t2": (0, 2.62, -2.7),
        "t3": (0, 2.42, -4.0), "t4": (0, 2.25, -5.2), "tip": (0, 2.05, -6.6),
        "n1": (0, 2.8, 1.5), "n2": (0, 3.15, 2.3), "head": (0, 3.62, 2.92),
        "snout": (0, 3.42, 4.3), "jaw": (0, 3.5, 2.98), "jaw_tip": (0, 3.38, 4.22),
    }
    bones = spine_bones(j)
    key = [
        [-6.6, 2.05, 0.03, 0.03, 0.03],
        [-5.6, 2.18, 0.12, 0.2, 0.17],
        [-4.5, 2.35, 0.21, 0.35, 0.31],
        [-3.4, 2.5, 0.33, 0.5, 0.48],
        [-2.3, 2.68, 0.5, 0.66, 0.68],
        [-1.2, 2.82, 0.68, 0.8, 0.88],
        [-0.1, 2.84, 0.8, 0.84, 1.0],
        [0.9, 2.74, 0.74, 0.76, 0.92],
        [1.6, 2.8, 0.54, 0.56, 0.64],
        [2.15, 3.08, 0.44, 0.48, 0.56],
        [2.6, 3.42, 0.35, 0.38, 0.44],
        [2.95, 3.62, 0.27, 0.3, 0.34],
    ]
    m.add("body", loft(spine(key, 4), 24))
    # A long, low head: deep cheeks, a snout that slopes down and spreads
    # into a broad flat bill.
    skull = [
        [2.82, 3.7, 0.22, 0.26, 0.2, 2.4, 0.7],
        [3.08, 3.72, 0.25, 0.27, 0.2, 2.8, 0.55],
        [3.38, 3.64, 0.21, 0.22, 0.17, 2.8, 0.5],
        [3.68, 3.54, 0.155, 0.17, 0.12, 2.6, 0.6],
        [3.94, 3.46, 0.15, 0.12, 0.085, 2.6, 0.85],
        [4.12, 3.42, 0.19, 0.085, 0.06, 3.2, 1.0],
        [4.25, 3.41, 0.2, 0.06, 0.045, 3.2],
        [4.31, 3.405, 0.11, 0.035, 0.03],
        [4.325, 3.405, 0.0, 0.0, 0.0],
    ]
    m.add("body", loft(spine(skull, 4), 28))
    jaw, lip = jaw_under(skull, [(2.95, 0.15), (3.2, 0.17), (3.5, 0.12), (3.8, 0.08), (4.05, 0.06), (4.22, 0.05), (4.27, 0.0)], k=0.9, up=0.06)
    m.add("jaw", loft(spine(jaw, 4), 20))
    tongue(m, jaw)
    ey = eye_at(skull, 3.12)
    eyes(m, ey, 0.05, brow=0.6, pupil="round")
    # A low fleshy comb along the top of the head, as the mummified
    # Edmontosaurus skins show.
    r = ring_at(skull, 3.0)
    m.add("body", plate(V((0, r[0] + r[2] - 0.06, 2.98)), 0.13, 0.42, V((0, 0, -0.3)), th=0.04))
    comb = V((0, r[0] + r[2] + 0.04, 2.95))
    for sx in (1.0, -1.0):
        # Cheek muscle, the long nasal hollow, nostrils near the bill.
        m.add("body", ellipsoid(V((sx * 0.19, 3.62, 3.0)), (0.08, 0.15, 0.16)))
        r = ring_at(skull, 3.7)
        m.add("carve", ellipsoid(V((sx * (side_x(r, r[2] * 0.45) + 0.03), r[0] + r[2] * 0.45, 3.72)), (0.055, 0.05, 0.28), (-0.12, 0, 0)))
        r = ring_at(skull, 4.02)
        m.add("carve", ellipsoid(V((sx * (side_x(r, r[2] * 0.5) * 0.85), r[0] + r[2] * 0.5, 4.02)), (0.035, 0.022, 0.06)))
        # Neck muscles into the shoulders.
        m.add("body", tube([V((sx * 0.14, 3.55, 2.85)), V((sx * 0.24, 3.15, 2.25)), V((sx * 0.32, 2.75, 1.5))], [0.18, 0.24, 0.3], 12))
    # A soft crest of skin along the back: a row of low bumps.
    ridge(m, key, -5.8, 2.6, 30, 0.09)
    body_folds(m, j, key, neck=1.2, belly=0.8, tail=1.0)
    m.add("body", ellipsoid(V((0, 2.15, 0.9)), (0.5, 0.55, 0.65)))
    for sx in (1.0, -1.0):
        m.add("body", ellipsoid(V((sx * 0.6, 2.5, -0.35)), (0.38, 0.8, 0.7), (-0.35, 0, sx * 0.08)))
        m.add("body", ellipsoid(V((sx * 0.32, 2.62, -1.8)), (0.3, 0.42, 1.2), (0.08, 0, 0)))
        m.add("body", ellipsoid(V((sx * 0.48, 2.55, 1.2)), (0.22, 0.32, 0.32)))
    hoof = [(-0.32, 0.3, 0.075, 0.07), (0.0, 0.36, 0.08, 0.08), (0.32, 0.3, 0.075, 0.07)]
    leg(m, bones, "hind", (0.62, 2.62, -0.45), (0.72, 1.6, 0.2), (0.68, 0.5, -0.4), (0.68, 0.1, 0.05),
        [0.55, 0.45, 0.28, 0.2, 0.14, 0.16], hoof, muscle=0.9, wrinkly=0.3)
    leg(m, bones, "front", (0.5, 2.45, 1.2), (0.56, 1.5, 1.0), (0.55, 0.45, 1.3), (0.55, 0.08, 1.42),
        [0.26, 0.2, 0.15, 0.12, 0.1, 0.11], [(-0.3, 0.14, 0.045, 0.04), (0.0, 0.17, 0.048, 0.045), (0.3, 0.14, 0.045, 0.04)], wrinkly=0.3)
    lz = np.linspace(2.95, 4.3, 24)
    ly = np.array([lip(z)[0] for z in lz])

    def paint(maps):
        # Olive-grey back, khaki flanks, cream belly; broken dark bands
        # over the back, a line of pale spots low on the flank, a rusty comb.
        P = maps["pos"]
        up = dorsal(maps)
        c = coat(maps, (0.29, 0.29, 0.21), (0.55, 0.49, 0.34), (0.85, 0.8, 0.65), back_at=0.25)
        b = bands(maps, 3.0, warp=3.5, width=0.27, slant=0.6) * up * smoothstep(2.8, 2.2, P[..., 2])
        c = lerp(c, C((0.2, 0.19, 0.14)), b * (0.5 + 0.5 * maps["noise"][..., 1]) * 0.9)
        flank = smoothstep(0.25, 0.0, np.abs(maps["nrm"][..., 1] + 0.05)) * smoothstep(2.0, 1.0, np.abs(P[..., 2] + 0.5))
        c = lerp(c, C((0.86, 0.82, 0.68)), spots(maps, 0.09, 0.7) * flank * 0.8)
        cd = np.sqrt(P[..., 0] ** 2 * 4 + (P[..., 1] - comb.y) ** 2 + (P[..., 2] - comb.z) ** 2 * 0.3)
        c = lerp(c, C((0.62, 0.3, 0.18)), smoothstep(0.16, 0.06, cd) * 0.85)
        c = skin_detail(maps, c)
        kind = base_kind(maps)
        # The bill: dark horn, top and bottom.
        bill = smoothstep(3.86, 4.0, P[..., 2] + (maps["noise"][..., 0] - 0.5) * 0.04) * (maps["id"] != M_TONGUE)
        c = lerp(c, C((0.3, 0.27, 0.24)), bill)
        kind = np.where(bill > 0.5, 0.6, kind)
        band = smoothstep(0.04, 0.015, np.abs(P[..., 1] - np.interp(P[..., 2], lz, ly))) * smoothstep(3.0, 3.15, P[..., 2]) * (1 - bill)
        c = lerp(c, C((0.8, 0.74, 0.6)), band * 0.5)
        mouth_lips(maps, c, kind, 2.95, 4.27, lip)
        parts(maps, m, c, kind, (0.55, 0.4, 0.17), claw=((0.2, 0.18, 0.16), (0.38, 0.34, 0.3)), tongue=(0.72, 0.38, 0.36))
        return c, kind

    return Spec(m, bones, paint, voxel=0.026, faces=8000, jaw_faces=800)


# --- Ceratopsian -------------------------------------------------------------

def ceratopsian():
    m = lib.Model("ceratopsian")
    j = {
        "body": (0, 2.2, 0.0), "t1": (0, 2.2, -1.8), "t2": (0, 2.0, -2.6),
        "t3": (0, 1.85, -3.3), "t4": (0, 1.7, -3.9), "tip": (0, 1.55, -4.6),
        "n1": (0, 2.1, 1.6), "n2": (0, 2.1, 2.0), "head": (0, 2.15, 2.3),
        "snout": (0, 1.5, 4.22), "jaw": (0, 1.9, 2.55), "jaw_tip": (0, 1.42, 4.02),
    }
    bones = spine_bones(j)
    key = [
        [-4.6, 1.55, 0.03, 0.03, 0.03],
        [-3.9, 1.72, 0.15, 0.19, 0.17],
        [-3.0, 1.95, 0.32, 0.37, 0.34],
        [-2.2, 2.18, 0.58, 0.62, 0.62],
        [-1.3, 2.33, 0.92, 0.92, 0.98],
        [-0.3, 2.36, 1.1, 0.96, 1.1],
        [0.7, 2.3, 1.06, 0.92, 1.04],
        [1.5, 2.2, 0.84, 0.78, 0.84],
        [2.0, 2.15, 0.6, 0.6, 0.62],
        [2.4, 2.15, 0.48, 0.5, 0.52],
    ]
    m.add("body", loft(spine(key, 4), 24))
    # A great wedge of a head sloping down to a hooked beak.
    skull = [
        [2.2, 2.22, 0.46, 0.44, 0.4, 2.4, 0.75],
        [2.65, 2.18, 0.52, 0.45, 0.42, 2.7, 0.6],
        [3.15, 2.03, 0.4, 0.42, 0.34, 2.7, 0.5],
        [3.55, 1.87, 0.28, 0.36, 0.26, 2.5, 0.5],
        [3.9, 1.7, 0.18, 0.29, 0.19, 2.3, 0.55],
        [4.1, 1.57, 0.1, 0.19, 0.11, 2.2, 0.6],
        [4.2, 1.5, 0.04, 0.07, 0.04],
        [4.22, 1.49, 0.0, 0.0, 0.0],
    ]
    m.add("body", loft(spine(skull, 4), 28))
    jaw, lip = jaw_under(skull, [(2.5, 0.2), (2.95, 0.22), (3.4, 0.15), (3.75, 0.1), (3.98, 0.07), (4.08, 0.0)], k=0.9, up=0.08)
    m.add("jaw", loft(spine(jaw, 4), 20))
    tongue(m, jaw)
    ey = eye_at(skull, 2.95, up=0.45)
    eyes(m, ey, 0.05, brow=1.0, pupil="round")
    for sx in (1.0, -1.0):
        # Cheek horns (jugals) flaring out below the eye, nostrils, jaw muscle.
        m.add("body", tube([V((sx * 0.4, 2.0, 2.75)), V((sx * 0.55, 1.88, 2.74)), V((sx * 0.64, 1.75, 2.7))], [0.12, 0.08, 0.03], 10))
        r = ring_at(skull, 3.9)
        m.add("carve", ellipsoid(V((sx * (side_x(r, r[2] * 0.3) + 0.01), r[0] + r[2] * 0.3, 3.88)), (0.05, 0.05, 0.08)))
        m.add("body", ellipsoid(V((sx * 0.4, 2.15, 2.45)), (0.14, 0.25, 0.25)))
    # The frill: a broad shield rising back over the neck, its rim set with
    # knobs; it moves with the head.
    base = V((0, 2.5, 2.5))
    axis = V((0, 0.62, -0.78)).normalized()
    prof = [(0.0, 0.42), (0.25, 0.72), (0.55, 0.95), (0.85, 1.05), (1.15, 0.98), (1.38, 0.72), (1.5, 0.35), (1.53, 0.0)]
    rings = []
    for d, hw in prof:
        bend = V((0, 0, 0.14 * math.sin(math.pi * d / 1.53)))
        th = 0.11 - 0.04 * d / 1.53
        rings.append([base + axis * d * 1.05 + bend, hw, th, th, 2.2])
    rings[-1][1:4] = [0.0, 0.0, 0.0]
    m.add("frill", loft(catmull(rings, 4), 20))
    # A thick root where the frill meets the skull.
    m.add("frill", ellipsoid(base + axis * 0.1, (0.42, 0.2, 0.25), (-0.9, 0, 0)))
    fine = catmull(rings, 3)
    for k in range(2, len(fine) - 1, 2):
        c, hw = fine[k][0], fine[k][1]
        for sx in (1.0, -1.0):
            p = c + V((sx * hw * 0.98, 0, 0))
            m.add("frill", spike(p - V((sx * 0.03, 0, 0)), p + V((sx * 0.07, 0, 0)) + axis * 0.02, p + V((sx * 0.13, 0, 0)) + axis * 0.04, 0.06))
    top = rings[-2][0]
    m.add("frill", spike(top, top + axis * 0.1, top + axis * 0.2, 0.06))
    # Brow horns and a short nose horn.
    for sx in (1.0, -1.0):
        m.part(spike(V((sx * 0.25, 2.5, 2.9)), V((sx * 0.33, 3.0, 3.3)), V((sx * 0.38, 3.18, 3.95)), 0.13, segs=12), M_HORN, "head")
        m.add("body", ellipsoid(V((sx * 0.25, 2.48, 2.9)), (0.16, 0.12, 0.16)))
    m.part(spike(V((0, 2.05, 3.62)), V((0, 2.3, 3.7)), V((0, 2.45, 3.84)), 0.09, segs=10), M_HORN, "head")
    m.add("body", ellipsoid(V((0, 2.06, 3.62)), (0.1, 0.07, 0.12)))
    # Body: shoulders, hips, a low ridge.
    for sx in (1.0, -1.0):
        m.add("body", ellipsoid(V((sx * 0.75, 1.95, -1.0)), (0.42, 0.62, 0.62), (-0.25, 0, 0)))
        m.add("body", ellipsoid(V((sx * 0.78, 1.85, 1.15)), (0.36, 0.5, 0.45)))
    ridge(m, key, -4.2, 1.8, 18, 0.07)
    body_folds(m, j, key, neck=1.4, belly=1.0, tail=0.8)
    for sx in (1.0, -1.0):
        # Heavy creases behind the shoulder and in front of the thigh.
        m.fold((sx * 0.9, 1.75, 0.65), (0.35, 0.6, 0.4), (0, 0, 1), 0.12, 0.025)
        m.fold((sx * 0.85, 1.75, -0.45), (0.3, 0.55, 0.35), (0, 0, 1), 0.13, 0.02)
    hind_toes = [(-0.45, 0.12, 0.09, 0.07), (-0.15, 0.15, 0.1, 0.08), (0.15, 0.15, 0.1, 0.08), (0.45, 0.12, 0.09, 0.07)]
    front_toes = [(-0.5, 0.1, 0.075, 0.06), (-0.25, 0.12, 0.08, 0.06), (0.0, 0.13, 0.08, 0.06), (0.25, 0.12, 0.08, 0.06), (0.5, 0.1, 0.075, 0.06)]
    leg(m, bones, "hind", (0.8, 2.0, -1.0), (0.9, 1.15, -0.65), (0.88, 0.45, -1.05), (0.88, 0.1, -0.88),
        [0.6, 0.5, 0.36, 0.3, 0.24, 0.26], hind_toes, muscle=0.9, wrinkly=0.6)
    leg(m, bones, "front", (0.85, 1.85, 1.15), (1.0, 1.1, 0.95), (0.92, 0.42, 1.3), (0.92, 0.09, 1.42),
        [0.45, 0.38, 0.3, 0.24, 0.2, 0.22], front_toes, muscle=0.9, wrinkly=0.6)
    lz = np.linspace(2.5, 4.1, 24)
    ly = np.array([lip(z)[0] for z in lz])

    def paint(maps):
        # Warm grey-brown with darker blotches and a pale belly; the frill
        # a display of ochre with dark streaks and a pale rim.
        c1, c2 = (0.33, 0.29, 0.23), (0.78, 0.58, 0.34)
        P, ids = maps["pos"], maps["id"]
        up = dorsal(maps)
        c = coat(maps, c1, (0.52, 0.42, 0.3), (0.76, 0.68, 0.54), back_at=0.3)
        c = lerp(c, C((0.22, 0.18, 0.13)), blotches(maps, 0.6) * up * 0.8)
        c = lerp(c, C((0.62, 0.56, 0.45)), speckle(maps, 0.1) * up * 0.5)
        c = skin_detail(maps, c, cell=0.12)
        kind = base_kind(maps)
        # The frill's front face: a warm display colour with darker streaks
        # fanning out from the base and a pale scalloped rim.
        rel = P - np.array([0, 2.5, 2.5], np.float32)
        d = rel[..., 1] * 0.62 - rel[..., 2] * 0.78
        N = maps["nrm"]
        face = smoothstep(0.1, 0.4, N[..., 1] * 0.78 + N[..., 2] * 0.62) * (ids == M_PLATE)
        f = smoothstep(0.3, 0.75, d) * face
        ang = np.arctan2(P[..., 0], np.maximum(d, 0.01))
        streak = smoothstep(0.3, 0.8, np.sin(ang * 9.0 + (maps["noise"][..., 0] - 0.5) * 2.0)) * smoothstep(0.5, 1.1, d)
        fc = lerp(C(c2), C((0.55, 0.28, 0.16)), streak * 0.7)
        rim = smoothstep(1.2, 1.45, d + 0.25 * np.abs(P[..., 0]))
        fc = lerp(fc, C((0.88, 0.8, 0.6)), rim * 0.8)
        c = lerp(c, fc, f)
        # Beak.
        beak = smoothstep(3.78, 3.88, P[..., 2]) * (ids != M_HORN) * (ids != M_TONGUE)
        c = lerp(c, C((0.22, 0.2, 0.18)), beak)
        kind = np.where(beak > 0.5, 0.6, kind)
        mouth_lips(maps, c, kind, 2.5, 4.08, lip)
        # Horns: pale at the root, darkening to the tips.
        parts(maps, m, c, kind, (0.5, 0.36, 0.13), claw=((0.24, 0.21, 0.18), (0.42, 0.38, 0.32)), tongue=(0.7, 0.38, 0.36),
              horn=((0.84, 0.78, 0.64), (0.22, 0.19, 0.16)))
        return c, kind

    return Spec(m, bones, paint, voxel=0.028, faces=8500, jaw_faces=900, rigid=[("frill", "head", 1400, M_PLATE)])


# --- Stegosaur ---------------------------------------------------------------

def stegosaur():
    m = lib.Model("stegosaur")
    j = {
        "body": (0, 2.5, 0.0), "t1": (0, 2.75, -1.7), "t2": (0, 2.4, -3.0),
        "t3": (0, 2.0, -3.9), "t4": (0, 1.75, -4.6), "tip": (0, 1.55, -5.4),
        "n1": (0, 1.9, 1.3), "n2": (0, 1.62, 1.95), "head": (0, 1.48, 2.52),
        "snout": (0, 1.3, 3.26), "jaw": (0, 1.4, 2.6), "jaw_tip": (0, 1.25, 3.2),
    }
    bones = spine_bones(j)
    key = [
        [-5.4, 1.55, 0.03, 0.03, 0.03],
        [-4.6, 1.82, 0.13, 0.17, 0.15],
        [-3.6, 2.2, 0.28, 0.34, 0.31],
        [-2.6, 2.55, 0.46, 0.56, 0.54],
        [-1.6, 2.78, 0.72, 0.88, 0.86],
        [-0.5, 2.72, 0.88, 0.98, 1.0],
        [0.5, 2.42, 0.82, 0.88, 0.92],
        [1.2, 2.05, 0.58, 0.62, 0.66],
        [1.75, 1.75, 0.34, 0.36, 0.38],
        [2.25, 1.55, 0.25, 0.27, 0.29],
        [2.55, 1.48, 0.21, 0.23, 0.23],
    ]
    m.add("body", loft(spine(key, 4), 24))
    # A small, narrow, low head with a horny beak.
    skull = [
        [2.48, 1.48, 0.19, 0.2, 0.17, 2.4, 0.75],
        [2.7, 1.47, 0.19, 0.19, 0.15, 2.6, 0.6],
        [2.95, 1.4, 0.14, 0.14, 0.1, 2.6, 0.6],
        [3.15, 1.33, 0.09, 0.09, 0.065, 2.4, 0.8],
        [3.24, 1.31, 0.05, 0.05, 0.035],
        [3.26, 1.31, 0.0, 0.0, 0.0],
    ]
    m.add("body", loft(spine(skull, 4), 24))
    jaw, lip = jaw_under(skull, [(2.6, 0.12), (2.85, 0.1), (3.05, 0.065), (3.18, 0.045), (3.22, 0.0)], k=0.88, up=0.05)
    m.add("jaw", loft(spine(jaw, 4), 18))
    ey = eye_at(skull, 2.68, up=0.4)
    eyes(m, ey, 0.04, brow=0.8, pupil="round")
    # Small bony studs in the skin of the throat.
    for k in range(14):
        z = 1.95 + 0.42 * (k % 7) / 6.0
        sx = (0.06 + 0.07 * (k // 7)) * (1 if k % 2 else -1)
        rr = ring_at(key, z)
        m.add("body", ellipsoid(V((sx, rr[0] - rr[3] * 0.9, z)), (0.028, 0.022, 0.028), bands=5, segs=8))
    for sx in (1.0, -1.0):
        r = ring_at(skull, 3.12)
        m.add("carve", ellipsoid(V((sx * (side_x(r, r[2] * 0.3) + 0.005), r[0] + r[2] * 0.3, 3.12)), (0.025, 0.02, 0.035)))
    # Hips high, shoulders low.
    for sx in (1.0, -1.0):
        m.add("body", ellipsoid(V((sx * 0.68, 2.35, -1.1)), (0.38, 0.75, 0.7), (-0.25, 0, 0)))
        m.add("body", ellipsoid(V((sx * 0.55, 1.75, 1.05)), (0.28, 0.4, 0.38)))
        m.add("body", ellipsoid(V((sx * 0.3, 2.45, -2.4)), (0.28, 0.4, 1.0), (0.3, 0, 0)))
    m.add("body", ellipsoid(V((0, 1.55, 0.8)), (0.45, 0.45, 0.6)))
    body_folds(m, j, key, neck=1.3, belly=1.0, tail=1.0)
    # Two staggered rows of plates, biggest over the hips, each rigid on the
    # bone of the back beneath it; four tail spikes.
    zs = [z for z, _, _, _, _ in key]
    def bone_at(z):
        for bz, bn in [(1.3, "neck1"), (-1.7, "body"), (-3.0, "tail1"), (-3.9, "tail2"), (-4.6, "tail3")]:
            if z > bz:
                return bn
        return "tail4"
    plates = []
    for k in range(15):
        z = -4.3 + k * 0.43
        f = min(1.0, max(0.0, (z + 4.6) / 6.6))
        sz = 0.28 + 0.72 * math.sin(math.pi * f) ** 1.3
        sx = 1.0 if k % 2 == 0 else -1.0
        y = top_at(key, z) - 0.1
        b = V((sx * 0.1, y, z))
        plates.append((b, sz))
        m.part(plate(b, 1.25 * sz, 1.05 * sz, V((sx * 0.14, 0, -0.12)), th=0.05 * (0.6 + 0.4 * sz)), M_PLATE, bone_at(z))
    for k in range(2):
        z = -4.6 - k * 0.42
        ty = top_at(key, z) - 0.04
        for sx in (1.0, -1.0):
            p = V((sx * 0.05, ty, z))
            m.part(spike(p, p + V((sx * 0.35, 0.3, -0.05)), p + V((sx * 0.8, 0.5, -0.2)), 0.08, segs=10), M_HORN, "tail4")
            m.add("body", ellipsoid(p + V((sx * 0.06, 0.02, 0)), (0.09, 0.07, 0.1)))
    hoof = [(-0.35, 0.12, 0.09, 0.07), (0.0, 0.14, 0.095, 0.08), (0.35, 0.12, 0.09, 0.07)]
    leg(m, bones, "hind", (0.72, 2.45, -1.1), (0.8, 1.38, -0.75), (0.78, 0.45, -1.05), (0.78, 0.09, -0.86),
        [0.6, 0.46, 0.36, 0.28, 0.22, 0.25], hoof, muscle=0.9, wrinkly=0.6)
    leg(m, bones, "front", (0.62, 1.75, 1.05), (0.72, 1.0, 0.88), (0.7, 0.38, 1.18), (0.7, 0.08, 1.3),
        [0.38, 0.3, 0.25, 0.2, 0.16, 0.18], [(-0.45, 0.09, 0.065, 0.05), (-0.15, 0.1, 0.07, 0.05), (0.15, 0.1, 0.07, 0.05), (0.45, 0.09, 0.065, 0.05)], muscle=0.9, wrinkly=0.6)
    tz, ty_ = top_y(key)

    def paint(maps):
        # Dusky green-grey with rows of dark spots, a pale belly; plates
        # flushed rust at the edge and veined (they carried blood vessels).
        c1, c2 = (0.3, 0.34, 0.25), (0.78, 0.5, 0.28)
        P, ids = maps["pos"], maps["id"]
        up = dorsal(maps)
        c = coat(maps, c1, (0.47, 0.49, 0.36), (0.78, 0.74, 0.6), back_at=0.3)
        c = lerp(c, C((0.15, 0.17, 0.12)), spots(maps, 0.17, 0.7) * up * 0.9)
        c = lerp(c, C((0.22, 0.24, 0.18)), bands(maps, 4.0, warp=2.0, width=0.2) * smoothstep(-2.5, -3.5, P[..., 2]) * up * 0.7)
        c = skin_detail(maps, c)
        kind = base_kind(maps)
        beak = smoothstep(3.08, 3.15, P[..., 2]) * (P[..., 1] < 1.6)
        c = lerp(c, C((0.22, 0.2, 0.18)), beak)
        kind = np.where(beak > 0.5, 0.6, kind)
        mouth_lips(maps, c, kind, 2.6, 3.22, lip)
        parts(maps, m, c, kind, (0.5, 0.35, 0.12), claw=((0.22, 0.2, 0.17), (0.4, 0.37, 0.32)),
              horn=((0.8, 0.75, 0.62), (0.2, 0.18, 0.15)))
        # Plates: hide at the base, flushing to orange-red towards the edge.
        pl = ids == M_PLATE
        h = P[..., 1] - np.interp(P[..., 2], tz, ty_)
        t = smoothstep(-0.05, 0.6, h)
        pc = lerp(lerp(C(c1), C(c2), t), C((0.72, 0.28, 0.18)), smoothstep(0.5, 0.9, h) * 0.6)
        pc = pc * (0.85 + 0.3 * maps["noise"][..., 1])[..., None]
        # Branching grooves of blood vessels running up the plate.
        n2 = maps["noise2"]
        vein = smoothstep(0.06, 0.0, np.abs(np.sin(P[..., 2] * 11.0 + (maps["noise"][..., 0] - 0.5) * 6.0 + (n2[..., 0] - 0.5) * 2.0 + P[..., 1] * 3.0)))
        pc = lerp(pc, pc * 0.6, vein * smoothstep(0.0, 0.3, h) * 0.8)
        c[pl] = pc[pl]
        kind[pl] = 1.0
        return c, kind

    return Spec(m, bones, paint, voxel=0.026, faces=8000, jaw_faces=500)


# --- Sauropod ----------------------------------------------------------------

def sauropod():
    m = lib.Model("sauropod")
    j = {
        "body": (0, 5.6, 0.0), "t1": (0, 5.6, -2.9), "t2": (0, 4.8, -5.4),
        "t3": (0, 3.8, -7.6), "t4": (0, 3.1, -9.3), "tip": (0, 2.6, -11.2),
        "n1": (0, 6.2, 2.4), "n2": (0, 8.5, 4.1), "head": (0, 11.02, 5.45),
        "snout": (0, 10.86, 6.42), "jaw": (0, 10.82, 5.55), "jaw_tip": (0, 10.78, 6.36),
    }
    bones = spine_bones(j)
    key = [
        [-11.2, 2.6, 0.05, 0.05, 0.05],
        [-9.6, 3.0, 0.2, 0.24, 0.22],
        [-8.0, 3.6, 0.4, 0.46, 0.44],
        [-6.3, 4.3, 0.64, 0.72, 0.7],
        [-4.6, 4.95, 0.95, 1.05, 1.05],
        [-2.9, 5.4, 1.3, 1.4, 1.45],
        [-1.1, 5.65, 1.55, 1.6, 1.75],
        [0.7, 5.8, 1.6, 1.65, 1.8],
        [2.1, 6.05, 1.35, 1.4, 1.45],
        [3.0, 6.7, 0.92, 0.95, 0.95],
        [3.6, 7.6, 0.66, 0.68, 0.68],
        [4.15, 8.65, 0.5, 0.52, 0.56],
        [4.7, 9.7, 0.4, 0.42, 0.46],
        [5.15, 10.5, 0.33, 0.35, 0.38],
        [5.45, 10.98, 0.28, 0.3, 0.3],
    ]
    m.add("body", loft(spine(key, 4), 26))
    # A small head with a tall arch over the nostrils and a broad, blunt muzzle.
    skull = [
        [5.38, 11.06, 0.25, 0.3, 0.24, 2.4, 0.7],
        [5.62, 11.1, 0.27, 0.5, 0.22, 2.6, 0.5],
        [5.88, 11.0, 0.25, 0.38, 0.18, 2.6, 0.55],
        [6.12, 10.9, 0.22, 0.17, 0.13, 2.8, 0.8],
        [6.32, 10.86, 0.19, 0.11, 0.09, 2.8, 0.9],
        [6.41, 10.85, 0.1, 0.06, 0.05],
        [6.44, 10.85, 0.0, 0.0, 0.0],
    ]
    m.add("body", loft(spine(skull, 4), 24))
    jaw, lip = jaw_under(skull, [(5.5, 0.14), (5.8, 0.13), (6.1, 0.1), (6.3, 0.08), (6.38, 0.0)], k=0.9, up=0.06)
    m.add("jaw", loft(spine(jaw, 4), 18))
    ey = eye_at(skull, 5.52, up=0.3)
    eyes(m, ey, 0.05, brow=0.7, pupil="round")
    for sx in (1.0, -1.0):
        m.add("carve", ellipsoid(V((sx * 0.1, 11.56, 5.68)), (0.06, 0.05, 0.1)))
        # Neck: a ridge of muscle down each side.
        m.add("body", tube([V((sx * 0.2, 10.6, 5.2)), V((sx * 0.32, 9.0, 4.4)), V((sx * 0.48, 7.4, 3.4)), V((sx * 0.75, 6.3, 2.3))], [0.18, 0.26, 0.38, 0.5], 12))
        m.add("body", ellipsoid(V((sx * 1.1, 5.3, 2.0)), (0.6, 0.9, 0.8)))
        m.add("body", ellipsoid(V((sx * 1.05, 5.1, -2.3)), (0.62, 1.0, 0.95), (-0.15, 0, 0)))
    # Spoon-shaped teeth at the front of the mouth.
    upper, lower = [], []
    for k in range(6):
        z = 5.95 + k * 0.08
        ly, lx = lip(z)
        upper.append(V((lx * 0.85, ly + 0.03, z)))
        lower.append(V((lx * 0.7, ly - 0.01, z - 0.02)))
    teeth(m, upper, 0.045, True, "head")
    teeth(m, lower, 0.035, False, "jaw")
    ridge(m, key, -10.0, 5.0, 34, 0.14)
    body_folds(m, j, key, neck=1.6, belly=1.0, tail=1.0)
    # Extra creases down the long neck, under the throat.
    for t in (0.2, 0.45, 0.7, 0.9):
        p = V(j["n1"]).lerp(V(j["head"]), t)
        rr = ring_at(key, p.z)
        rad = max(rr[1], rr[2])
        m.fold((0, p.y - rad * 0.4, p.z), (rad * 1.3, rad * 1.1, rad * 1.3), (0, 0.6, 0.8), rad * 0.2, rad * 0.05, facing=(0, -1, 0.3), face_min=-0.2)
    leg(m, bones, "hind", (1.15, 5.4, -2.3), (1.22, 3.0, -1.95), (1.2, 0.9, -2.25), (1.2, 0.12, -2.05),
        [0.95, 0.72, 0.6, 0.52, 0.48, 0.55], [(-0.5, 0.14, 0.1, 0.12), (-0.15, 0.16, 0.11, 0.14), (0.2, 0.16, 0.11, 0.12), (0.55, 0.13, 0.1, 0.0)], muscle=0.8, wrinkly=1.0)
    leg(m, bones, "front", (1.15, 5.7, 2.0), (1.22, 3.3, 1.85), (1.2, 0.95, 2.05), (1.2, 0.12, 2.15),
        [0.85, 0.66, 0.56, 0.5, 0.46, 0.52], [(-0.4, 0.12, 0.1, 0.0), (0.0, 0.14, 0.11, 0.12), (0.4, 0.12, 0.1, 0.0)], muscle=0.8, wrinkly=1.0)

    def paint(maps):
        # Slate-brown back, sandy grey flanks, a pale throat and belly;
        # soft darker bands ringing the neck and faint blotches.
        P = maps["pos"]
        up = dorsal(maps)
        c = coat(maps, (0.32, 0.28, 0.22), (0.56, 0.49, 0.38), (0.78, 0.72, 0.6), back_at=0.3)
        neck = smoothstep(2.6, 3.4, P[..., 2]) * smoothstep(6.0, 5.2, P[..., 2])
        nb = smoothstep(0.2, 0.7, np.sin((P[..., 1] * 0.8 + P[..., 2] * 0.6) * 4.5 + (maps["noise"][..., 0] - 0.5) * 3.0))
        c = lerp(c, C((0.36, 0.33, 0.28)), nb * neck * up * 0.6)
        c = lerp(c, C((0.38, 0.35, 0.3)), blotches(maps, 0.4) * up * 0.5)
        c = skin_detail(maps, c, cell=0.12, dust_h=0.9)
        kind = base_kind(maps)
        mouth_lips(maps, c, kind, 5.5, 6.38, lip)
        parts(maps, m, c, kind, (0.45, 0.35, 0.15), claw=((0.25, 0.23, 0.2), (0.42, 0.4, 0.35)), tooth=((0.7, 0.64, 0.5), (0.92, 0.9, 0.82)))
        return c, kind

    return Spec(m, bones, paint, voxel=0.045, faces=9000, jaw_faces=500, ray=0.35)


# --- Tyrannosaur and spinosaur ---------------------------------------------------

def _hunter_head(m, skull, jaw_rows, eye_z, eye_r, brow, n_teeth, tooth, tooth_z, up=0.08, straight=False):
    """The parts every big meat-eater's head shares: the lower jaw fitted
    under the skull, tongue, eyes, nostrils, a hollow in front of each eye
    and rows of teeth. Returns lip(z) and the eye's height."""
    jaw, lip = jaw_under(skull, jaw_rows, k=0.93, up=up)
    m.add("jaw", loft(spine(jaw, 4), 20))
    tongue(m, jaw)
    ey = eye_at(skull, eye_z)
    eyes(m, ey, eye_r, brow=brow)
    z0, z1 = skull[0][0], skull[-1][0]
    ln = z1 - z0
    for sx in (1.0, -1.0):
        z = eye_z + ln * 0.2
        r = ring_at(skull, z)
        m.add("carve", ellipsoid(V((sx * (side_x(r, 0.02) + 0.04), r[0] + 0.02, z)), (0.07, r[2] * 0.33, ln * 0.1)))
        z = z1 - ln * 0.1
        r = ring_at(skull, z)
        m.add("carve", ellipsoid(V((sx * (side_x(r, r[2] * 0.35) + 0.012), r[0] + r[2] * 0.35, z)), (0.03, 0.022, 0.05)))
    upper, lower, usz, lsz = [], [], [], []
    for k in range(n_teeth):
        f = k / (n_teeth - 1)
        z = tooth_z[0] + (tooth_z[1] - tooth_z[0]) * f
        ly, lx = lip(z)
        upper.append(V((lx * 0.95, ly + 0.035, z)))
        if straight:
            # Cones of much the same size, a little longer at the tip of the snout.
            usz.append(tooth * (0.8 + 0.5 * smoothstep(0.75, 1.0, f)) * (1.0 - 0.12 * (k % 2)))
        else:
            usz.append(tooth * (0.75 + 0.5 * math.sin(math.pi * (0.25 + 0.6 * f))) * (1.0 - 0.15 * (k % 3 == 1)))
        lower.append(V((lx * 0.72, ly - 0.01, z - 0.02)))
        lsz.append(usz[-1] * 0.8)
    teeth(m, upper, usz, True, "head")
    teeth(m, lower, lsz, False, "jaw")
    return lip, ey


def _hunter_face(maps, c, kind, lip, ey, z0, z1, lip_col):
    """Pale lips, a dark mask round the eye and the inside of the mouth."""
    P = maps["pos"]
    lz = np.linspace(z0, z1, 32)
    ly = np.interp(P[..., 2], lz, np.array([lip(z)[0] for z in lz]))
    on = smoothstep(z0 + 0.1, z0 + 0.3, P[..., 2]) * (P[..., 2] < z1 - 0.03) * (np.abs(P[..., 0]) > 0.04)
    c = lerp(c, C(lip_col), smoothstep(0.05, 0.015, np.abs(P[..., 1] - ly)) * on * 0.55)
    ed = np.sqrt((np.abs(P[..., 0]) - ey[0]) ** 2 + (P[..., 1] - ey[1]) ** 2 + ((P[..., 2] - ey[2]) * 0.7) ** 2)
    c = c * (1.0 - 0.35 * smoothstep(0.13, 0.05, ed))[..., None]
    mouth_lips(maps, c, kind, z0, z1, lip)
    return c


def tyrannosaur():
    """The biggest land predator here: about 12.5 m, a huge deep skull with
    wide cheeks and forward-facing eyes, a barrel chest, pillar legs and
    arms so small they barely show."""
    m = lib.Model("tyrannosaur")
    j = {
        "body": (0, 3.5, 0.0), "t1": (0, 3.5, -1.3), "t2": (0, 3.35, -2.8),
        "t3": (0, 3.15, -4.3), "t4": (0, 2.95, -5.7), "tip": (0, 2.75, -7.4),
        "n1": (0, 3.75, 1.5), "n2": (0, 4.2, 2.05), "head": (0, 4.62, 2.5),
        "snout": (0, 4.46, 4.0), "jaw": (0, 4.38, 2.56), "jaw_tip": (0, 4.24, 3.92),
    }
    bones = spine_bones(j)
    key = [
        [-7.4, 2.74, 0.03, 0.03, 0.03],
        [-6.4, 2.86, 0.14, 0.19, 0.19],
        [-5.1, 3.02, 0.28, 0.38, 0.4],
        [-3.8, 3.2, 0.46, 0.56, 0.64],
        [-2.4, 3.38, 0.66, 0.72, 0.92],
        [-1.1, 3.5, 0.82, 0.86, 1.18],
        [0.1, 3.5, 0.92, 0.88, 1.42],
        [1.0, 3.5, 0.86, 0.82, 1.38],
        [1.6, 3.7, 0.7, 0.72, 1.06],
        [2.0, 4.05, 0.58, 0.62, 0.82],
        [2.3, 4.4, 0.52, 0.54, 0.66],
        [2.6, 4.6, 0.46, 0.47, 0.54],
    ]
    m.add("body", loft(spine(key, 4), 24))
    # The skull (about 1.5 m): very wide behind the eyes, pinched in front of
    # them, with a deep, blunt snout.
    skull = [
        [2.42, 4.68, 0.38, 0.34, 0.3, 2.4, 0.7],
        [2.68, 4.68, 0.52, 0.4, 0.35, 2.8, 0.55],
        [3.0, 4.64, 0.42, 0.39, 0.34, 2.9, 0.45],
        [3.3, 4.58, 0.32, 0.35, 0.31, 2.9, 0.5],
        [3.62, 4.52, 0.28, 0.32, 0.28, 2.8, 0.6],
        [3.84, 4.48, 0.23, 0.26, 0.23, 2.6, 0.7],
        [3.95, 4.45, 0.13, 0.14, 0.13, 2.2],
        [3.98, 4.44, 0.0, 0.0, 0.0],
    ]
    m.add("body", loft(spine(skull, 4), 28))
    lip, ey = _hunter_head(m, skull, [(2.52, 0.22), (2.82, 0.28), (3.15, 0.24), (3.48, 0.2), (3.74, 0.17), (3.88, 0.1), (3.93, 0.0)],
                           2.8, 0.06, 1.25, 11, 0.115, (2.98, 3.87), up=0.1)
    for sx in (1.0, -1.0):
        # Jaw muscles bulging at the back of the skull, over the jaw joint.
        m.add("body", ellipsoid(V((sx * 0.36, 4.62, 2.6)), (0.14, 0.24, 0.24), (0.25, 0, 0)))
        # Rough, lumpy nasals down the top of the snout.
        pts = [V((sx * 0.09, 0, z)) for z in (3.05, 3.35, 3.65, 3.86)]
        for p in pts:
            r = ring_at(skull, p.z)
            p.y = r[0] + r[2] - 0.015
        m.add("body", tube(pts, [0.06, 0.055, 0.045, 0.03], 10))
        for k in range(6):
            p = pts[0].lerp(pts[2], k / 5)
            m.add("body", ellipsoid(p + V((sx * 0.01, 0.035, 0)), (0.035, 0.028, 0.045), bands=5, segs=8))
        # A knob of bone over and behind each eye.
        r = ring_at(skull, 2.74)
        cy = r[0] + r[2] * 0.8
        cx = side_x(r, r[2] * 0.8) * sx
        m.add("body", ellipsoid(V((cx * 0.96, cy + 0.03, 2.72)), (0.06, 0.06, 0.13), bands=6, segs=10))
        # A bull neck running down into the shoulders.
        m.add("body", tube([V((sx * 0.22, 4.45, 2.35)), V((sx * 0.33, 4.0, 1.95)), V((sx * 0.42, 3.5, 1.3))], [0.28, 0.33, 0.36], 12))
    # Throat and dewlap, chest, hips, tail base and shoulders.
    m.add("body", ellipsoid(V((0, 4.05, 2.35)), (0.3, 0.36, 0.42), (0.6, 0, 0)))
    m.add("body", ellipsoid(V((0, 2.65, 1.05)), (0.6, 0.62, 0.8)))
    for sx in (1.0, -1.0):
        m.add("body", ellipsoid(V((sx * 0.7, 2.95, 0.15)), (0.5, 1.05, 0.82), (-0.42, 0, sx * 0.08)))
        m.add("body", ellipsoid(V((sx * 0.38, 3.2, -1.8)), (0.38, 0.5, 1.4), (0.08, 0, 0)))
        m.add("body", ellipsoid(V((sx * 0.56, 3.3, 1.35)), (0.26, 0.36, 0.4)))
    ridge(m, key, -6.4, 2.2, 22, 0.08)
    body_folds(m, j, key, neck=1.3, belly=1.0, tail=1.0, gular=1.2)
    # Arms: tiny, with two clawed fingers.
    for sx in (1.0, -1.0):
        side = "L" if sx > 0 else "R"
        sh = V((sx * 0.6, 3.0, 1.55))
        el = V((sx * 0.68, 2.62, 1.66))
        wr = V((sx * 0.62, 2.42, 1.98))
        bones.append(("arm_" + side, "body", tuple(sh), tuple(el)))
        bones.append(("forearm_" + side, "arm_" + side, tuple(el), tuple(wr)))
        m.add("body", tube([sh + V((-sx * 0.06, 0.06, 0)), sh, sh.lerp(el, 0.5), el, el.lerp(wr, 0.5), wr], [0.19, 0.16, 0.12, 0.095, 0.08, 0.065], 14, steps=2))
        for k in range(2):
            d = V((sx * (k - 0.5) * 0.3, -0.5, 0.85)).normalized()
            fe = wr + d * 0.17
            m.add("body", tube([wr, wr.lerp(fe, 0.5) + V((0, 0.015, 0)), fe], [0.045, 0.037, 0.03], 10))
            m.part(spike(fe - d * 0.02, fe + d * 0.07, fe + d * 0.13 + V((0, -0.07, 0)), 0.03), M_CLAW, "forearm_" + side)
    toes = [(-0.3, 0.5, 0.095, 0.18), (0.0, 0.62, 0.1, 0.2), (0.3, 0.5, 0.095, 0.18), (math.pi * 0.85, 0.18, 0.06, 0.08)]
    leg(m, bones, "", (0.7, 3.35, -0.15), (0.84, 2.0, 0.6), (0.78, 0.62, -0.38), (0.78, 0.12, 0.14),
        [0.78, 0.62, 0.36, 0.27, 0.18, 0.2], toes, muscle=0.8)

    def paint(maps):
        # Dark umber back, earthy brown flanks, a buff belly; dark
        # irregular blotches, pale freckles, no stripes.
        P = maps["pos"]
        up = dorsal(maps)
        c = coat(maps, (0.22, 0.19, 0.14), (0.47, 0.39, 0.27), (0.8, 0.73, 0.58), back_at=0.25)
        c = lerp(c, C((0.17, 0.14, 0.1)), blotches(maps, 0.5) * up * 0.75)
        c = lerp(c, C((0.68, 0.6, 0.45)), speckle(maps, 0.12) * up * smoothstep(0.5, -0.1, maps["nrm"][..., 1]) * 0.6)
        c = skin_detail(maps, c, cell=0.12)
        kind = base_kind(maps)
        # Old scars of colour: a rusty flush over the face and down the neck.
        flush = smoothstep(2.0, 3.2, P[..., 2]) * smoothstep(4.2, 4.6, P[..., 1]) * (0.5 + 0.5 * maps["noise"][..., 0])
        c = lerp(c, C((0.52, 0.27, 0.17)), flush * 0.45)
        c = _hunter_face(maps, c, kind, lip, ey, 2.5, 3.93, (0.74, 0.66, 0.52))
        parts(maps, m, c, kind, (0.78, 0.46, 0.12), tongue=(0.7, 0.33, 0.33))
        return c, kind

    return Spec(m, bones, paint, voxel=0.03, faces=8500, jaw_faces=900, ray=0.25)


def spinosaur():
    """A fish-eater longer than any other predator: about 14 m, low on short
    legs, with a long narrow snout, strong clawed arms, a tall sail on its
    back and a deep, flat-sided tail for swimming."""
    m = lib.Model("spinosaur")
    j = {
        "body": (0, 2.7, 0.0), "t1": (0, 2.72, -1.4), "t2": (0, 2.6, -3.0),
        "t3": (0, 2.45, -4.6), "t4": (0, 2.3, -6.0), "tip": (0, 2.15, -7.8),
        "n1": (0, 2.8, 2.7), "n2": (0, 3.15, 3.5), "head": (0, 3.58, 4.2),
        "snout": (0, 3.4, 5.95), "jaw": (0, 3.42, 4.28), "jaw_tip": (0, 3.3, 5.88),
    }
    bones = spine_bones(j)
    key = [
        [-7.8, 2.15, 0.03, 0.05, 0.05],
        [-6.8, 2.24, 0.09, 0.34, 0.26],
        [-5.4, 2.38, 0.16, 0.5, 0.4],
        [-4.0, 2.5, 0.27, 0.6, 0.52],
        [-2.6, 2.62, 0.44, 0.66, 0.66],
        [-1.2, 2.7, 0.62, 0.74, 0.84],
        [0.0, 2.72, 0.72, 0.76, 0.98],
        [1.3, 2.7, 0.74, 0.74, 1.0],
        [2.3, 2.72, 0.64, 0.66, 0.9],
        [3.0, 2.92, 0.46, 0.48, 0.62],
        [3.6, 3.25, 0.34, 0.36, 0.42],
        [4.05, 3.5, 0.28, 0.3, 0.34],
        [4.3, 3.6, 0.25, 0.27, 0.3],
    ]
    m.add("body", loft(spine(key, 4), 24))
    # The skull (about 1.75 m): long, low and narrow, pinched behind a
    # spoon-shaped tip.
    skull = [
        [4.15, 3.62, 0.2, 0.2, 0.17, 2.4, 0.7],
        [4.42, 3.62, 0.25, 0.22, 0.18, 2.8, 0.55],
        [4.76, 3.57, 0.2, 0.19, 0.16, 2.8, 0.5],
        [5.1, 3.5, 0.14, 0.15, 0.125, 2.6, 0.6],
        [5.44, 3.45, 0.105, 0.115, 0.095, 2.6, 0.7],
        [5.67, 3.42, 0.085, 0.095, 0.08, 2.6, 0.8],
        [5.83, 3.4, 0.118, 0.088, 0.078, 2.6, 0.9],
        [5.93, 3.39, 0.07, 0.05, 0.045, 2.2],
        [5.96, 3.39, 0.0, 0.0, 0.0],
    ]
    m.add("body", loft(spine(skull, 4), 28))
    lip, ey = _hunter_head(m, skull, [(4.26, 0.13), (4.56, 0.15), (4.95, 0.11), (5.35, 0.085), (5.66, 0.07), (5.84, 0.065), (5.91, 0.0)],
                           4.5, 0.045, 0.8, 15, 0.062, (4.72, 5.88), up=0.055, straight=True)
    # A low crest on the snout in front of the eyes.
    r = ring_at(skull, 4.74)
    m.add("body", plate(V((0, r[0] + r[2] - 0.05, 4.74)), 0.2, 0.5, V((0, 0, -0.25)), th=0.045))
    for sx in (1.0, -1.0):
        m.add("body", ellipsoid(V((sx * 0.17, 3.58, 4.3)), (0.08, 0.13, 0.15), (0.25, 0, 0)))
        m.add("body", tube([V((sx * 0.13, 3.42, 4.05)), V((sx * 0.2, 3.1, 3.45)), V((sx * 0.3, 2.75, 2.6))], [0.17, 0.22, 0.28], 12))
    # The sail: one tall fin from the hips to the shoulders, part of the body.
    sail = []
    for k in range(15):
        f = k / 14
        z = -2.1 + 5.0 * f
        h = 0.05 + 1.95 * math.sin(math.pi * min(1.0, f * 1.08)) ** 0.62 * (1.0 - 0.1 * math.sin(math.pi * f * 3.0) ** 2)
        base = top_at(key, z) - 0.25
        sail.append([V((0, base + h * 0.5, z)), 0.085, h * 0.5, h * 0.5, 2.6])
    sail[0][1:4] = [0.03, 0.03, 0.03]
    sail[-1][1:4] = [0.03, 0.03, 0.03]
    m.add("body", loft(catmull(sail, 3), 14))
    body_folds(m, j, key, neck=1.0, belly=1.0, tail=0.8, gular=0.9)
    sail_z = np.array([r[0].z for r in sail], np.float32)
    sail_top = np.array([r[0].y + r[2] for r in sail], np.float32)
    back_z, back_y = top_y(key)
    # Body: a long chest, hips, tail base, shoulders.
    m.add("body", ellipsoid(V((0, 2.1, 1.9)), (0.5, 0.5, 0.8)))
    for sx in (1.0, -1.0):
        m.add("body", ellipsoid(V((sx * 0.55, 2.3, 0.1)), (0.36, 0.72, 0.6), (-0.42, 0, sx * 0.08)))
        m.add("body", ellipsoid(V((sx * 0.3, 2.5, -1.9)), (0.3, 0.44, 1.3), (0.08, 0, 0)))
        m.add("body", ellipsoid(V((sx * 0.5, 2.45, 2.3)), (0.26, 0.36, 0.4)))
    # Arms: long and strong, three fingers, the first with a great hooked claw.
    for sx in (1.0, -1.0):
        side = "L" if sx > 0 else "R"
        sh = V((sx * 0.56, 2.35, 2.35))
        el = V((sx * 0.68, 1.72, 2.25))
        wr = V((sx * 0.62, 1.3, 2.85))
        bones.append(("arm_" + side, "body", tuple(sh), tuple(el)))
        bones.append(("forearm_" + side, "arm_" + side, tuple(el), tuple(wr)))
        m.add("body", tube([sh + V((-sx * 0.06, 0.06, 0)), sh, sh.lerp(el, 0.5), el, el.lerp(wr, 0.5), wr], [0.24, 0.21, 0.16, 0.13, 0.11, 0.095], 14, steps=2))
        for k in range(3):
            d = V((math.sin((k - 1) * 0.3) * sx * 0.6, -0.55, 0.8)).normalized()
            fl = 0.3 if k > 0 else 0.24
            fe = wr + d * fl
            m.add("body", tube([wr, wr.lerp(fe, 0.5) + V((0, 0.02, 0)), fe], [0.062, 0.05, 0.04], 10))
            cl = 0.3 if k == 0 else 0.2
            m.part(spike(fe - d * 0.02, fe + d * cl * 0.55, fe + d * cl + V((0, -cl * 0.6, 0)), 0.042 if k == 0 else 0.034), M_CLAW, "forearm_" + side)
    toes = [(-0.32, 0.44, 0.075, 0.15), (0.0, 0.54, 0.08, 0.16), (0.32, 0.44, 0.075, 0.15), (math.pi * 0.85, 0.2, 0.055, 0.08)]
    leg(m, bones, "", (0.55, 2.55, -0.15), (0.67, 1.55, 0.42), (0.62, 0.5, -0.3), (0.62, 0.1, 0.12),
        [0.58, 0.46, 0.27, 0.2, 0.14, 0.16], toes, muscle=0.8)

    def paint(maps):
        # Blue-grey back, olive-grey flanks, a pale belly; dark
        # river-predator blotches along the flanks and bands on the tail.
        c1 = (0.3, 0.34, 0.33)
        P, nz = maps["pos"], maps["noise"]
        up = dorsal(maps)
        c = coat(maps, (0.22, 0.27, 0.27), (0.46, 0.47, 0.4), (0.83, 0.79, 0.65), back_at=0.25)
        c = lerp(c, C((0.16, 0.18, 0.16)), blotches(maps, 0.55, 0.04) * up * 0.8)
        c = lerp(c, C((0.17, 0.19, 0.17)), bands(maps, 3.2, warp=2.0, width=0.3) * smoothstep(-2.0, -3.0, P[..., 2]) * up * 0.8)
        c = skin_detail(maps, c)
        kind = base_kind(maps)
        # The sail: dark bars over the tall spines, flushing orange to its edge.
        back = np.interp(P[..., 2], back_z, back_y)
        top = np.interp(P[..., 2], sail_z, sail_top)
        on = smoothstep(0.02, 0.2, P[..., 1] - back) * (P[..., 2] > -2.1) * (P[..., 2] < 2.9) * (np.abs(P[..., 0]) < 0.2)
        t = np.clip((P[..., 1] - back) / np.maximum(top - back, 0.05), 0.0, 1.0)
        sc = lerp(C(c1) * 0.9, C((0.86, 0.48, 0.2)), smoothstep(0.25, 0.95, t))
        bars = smoothstep(0.3, 0.75, np.sin(P[..., 2] * 9.0 + (nz[..., 0] - 0.5) * 1.5))
        sc = lerp(sc, C((0.2, 0.17, 0.15)), bars * 0.55 * smoothstep(0.1, 0.4, t))
        sc = sc * (0.88 + 0.24 * nz[..., 1])[..., None]
        c = lerp(c, sc, on)
        c = _hunter_face(maps, c, kind, lip, ey, 4.25, 5.91, (0.82, 0.78, 0.64))
        parts(maps, m, c, kind, (0.8, 0.62, 0.15), tongue=(0.7, 0.36, 0.36))
        return c, kind

    return Spec(m, bones, paint, voxel=0.03, faces=9000, jaw_faces=800, ray=0.25)


SPECS = {
    "theropod": lambda: theropod(False),
    "raptor": lambda: theropod(True),
    "tyrannosaur": tyrannosaur,
    "spinosaur": spinosaur,
    "hadrosaur": hadrosaur,
    "ceratopsian": ceratopsian,
    "stegosaur": stegosaur,
    "sauropod": sauropod,
}
