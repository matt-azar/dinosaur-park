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
    def __init__(self, model, bones, paint, voxel=0.03, faces=7000, jaw_faces=900, tex=2048, details=(0.03, 0.012), ray=0.2):
        self.model = model
        self.bones = bones
        self.paint = paint
        self.voxel = voxel
        self.faces = faces
        self.jaw_faces = jaw_faces
        self.tex = tex
        self.details = details
        self.ray = ray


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


def leg(m, bones, kind, hip, knee, ankle, ball, r, toes, claw_mat=M_CLAW, mirror=True):
    """A leg on each side: a lofted limb from inside the body through knee
    and ankle to the foot, toes fused on, claws or nails as hard parts.
    r: radii at [hip, mid thigh, knee, mid shin, ankle, ball].
    toes: [(yaw, length, radius, claw length)]."""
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
        for yaw, ln, tr, cl in toes:
            yaw *= sx
            d = V((math.sin(yaw), 0, math.cos(yaw)))
            s = V((ba.x + d.x * r[5] * 0.45, tr * 0.9 + 0.012, ba.z + d.z * r[5] * 0.45))
            e = s + d * ln + V((0, -tr * 0.3, 0))
            pts = [s, s.lerp(e, 0.35) + V((0, tr * 0.25, 0)), s.lerp(e, 0.7) + V((0, tr * 0.1, 0)), e]
            m.add("body", tube(pts, [tr, tr * 0.85, tr * 0.8, tr * 0.62], 12))
            if cl > 0:
                m.part(spike(e - d * tr * 0.4 + V((0, tr * 0.05, 0)), e + d * cl * 0.6, e + d * cl + V((0, -tr * 1.05, 0)), tr * 0.7), claw_mat, "foot_" + tag)


def eyes(m, pos, r, brow=1.0):
    """Eyeballs (iris colour and a slit pupil) half hidden by lids in an
    almond opening, under a heavy brow. pos: the eyeball's centre (left)."""
    for sx in (1.0, -1.0):
        c = V((pos[0] * sx, pos[1], pos[2]))
        o = V((sx, 0, 0))
        m.add("carve", ellipsoid(c + o * r * 0.3, (r * 1.15, r * 1.05, r * 1.5)))
        m.part(ellipsoid(c, (r, r, r * 1.05), bands=10, segs=14), M_EYE, "head")
        m.part(ellipsoid(c + o * r * 0.93, (r * 0.1, r * 0.55, r * 0.14), bands=6, segs=8), M_PUPIL, "head")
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


def hide(maps, base, belly, back, pattern, accent, f=1.0, amount=0.8):
    """Countershaded hide with a pattern on the back and sides."""
    P, N, nz = maps["pos"], maps["nrm"], maps["noise"]
    top = np.clip(N[..., 1] * 0.5 + 0.5, 0, 1)
    c = lerp(C(belly), C(base), smoothstep(0.15, 0.45, top))
    c = lerp(c, C(back), smoothstep(0.55, 1.0, top) * 0.75)
    on_top = smoothstep(0.3, 0.6, top)
    n1, n2, vo = nz[..., 0], nz[..., 1], nz[..., 2]
    if pattern == "stripes":
        s = np.sin(P[..., 2] * f + (n1 - 0.5) * 2.5 + P[..., 1] * 0.9)
        m = smoothstep(0.35, 0.7, s) * on_top
    elif pattern == "spots":
        m = smoothstep(0.08, 0.02, vo * (0.6 + n1)) * on_top
    elif pattern == "dapple":
        m = smoothstep(0.55, 0.6, n1 + (n2 - 0.5) * 0.3) * on_top
    elif pattern == "bands":
        s = np.sin(P[..., 2] * f + (n1 - 0.5) * 3.0)
        m = smoothstep(0.45, 0.8, s) * smoothstep(0.45, 0.8, top)
    else:
        m = np.zeros_like(top)
    c = lerp(c, C(accent), m * amount)
    # Mottling, and darker skin between the big scales.
    c = c * (0.9 + 0.2 * n2)[..., None]
    c = c * (0.9 + 0.12 * smoothstep(0.1, 0.45, vo))[..., None]
    return c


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
            m.add("body", tube([V((cx * 0.95, cy - 0.02, 2.72)), V((cx, cy + 0.05, 2.6)), V((cx, cy + 0.07, 2.53)), V((cx * 0.95, cy + 0.01, 2.44))], [0.025, 0.045, 0.04, 0.02], 10, flat=0.6))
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
    eyes(m, (side_x(r, r[2] * 0.32) - 0.025, ey, 2.45), 0.052, brow=1.0 if not raptor else 0.7)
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
                m.part(ellipsoid(c, (0.012, 0.07, ln * 0.5), frame(d, (0, 0, 1)), bands=6, segs=8), M_FEATHER, "forearm_" + side)
    toes = [(-0.3, 0.42, 0.075, 0.16), (0.0, 0.52, 0.08, 0.17), (0.3, 0.42, 0.075, 0.16), (math.pi * 0.85, 0.16, 0.05, 0.07)]
    if raptor:
        toes = [(-0.08, 0.5, 0.07, 0.14), (0.22, 0.44, 0.065, 0.12), (math.pi * 0.85, 0.14, 0.045, 0.06)]
    leg(m, bones, "", (0.55 * w, 2.85, -0.15), (0.66 * w, 1.72, 0.5), (0.62 * w, 0.52, -0.32), (0.62 * w, 0.1, 0.12),
        [0.62 * w, 0.5 * w, 0.28 * w, 0.21 * w, 0.14 * w, 0.16 * w], toes)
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
            m.part(ellipsoid(root + d * ln * 0.5, (0.01, 0.028, ln * 0.5), frame(d, (0, 0, 1)), bands=6, segs=8), M_FEATHER, "head")
        for k in range(9):
            a = (k - 4) / 4 * 0.9
            root = V((0, 2.32, -6.1 - 0.12 * abs(k - 4)))
            d = V((math.sin(a), -0.02, -math.cos(a)))
            ln = 0.75 - 0.08 * abs(k - 4)
            m.part(ellipsoid(root + d * ln * 0.5, (0.09, 0.012, ln * 0.5), frame(d, (0, 1, 0)), bands=6, segs=8), M_FEATHER, "tail4")

    def paint(maps, c1=(0.56, 0.4, 0.27), c2=(0.82, 0.68, 0.48)):
        if raptor:
            c1, c2 = (0.46, 0.41, 0.34), (0.75, 0.3, 0.2)
            c = hide(maps, c1, (0.86, 0.8, 0.7), np.array(c1) * 0.85, "stripes", c2, 4.4, 0.75)
        else:
            c = hide(maps, c1, c2, np.array(c1) * 0.72, "stripes", np.array(c1) * 0.4, 3.0, 0.9)
        kind = base_kind(maps)
        P = maps["pos"]
        if raptor:
            # A dark stripe through the eye.
            d = np.abs(P[..., 1] - ey + (P[..., 2] - 2.45) * 0.15)
            ends = smoothstep(2.15, 2.3, P[..., 2]) * smoothstep(3.0, 2.75, P[..., 2])
            mask = smoothstep(0.06, 0.03, d + (maps["noise"][..., 0] - 0.5) * 0.03) * ends * (np.abs(P[..., 0]) > 0.05)
            c = c * (1.0 - 0.6 * mask)[..., None]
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
        return finish(maps, c, kind, [
            (M_TOOTH, (0.93, 0.9, 0.8), 0.6), (M_CLAW, (0.16, 0.14, 0.12), 0.6), (M_HORN, (0.55, 0.25, 0.16), 0.6),
            (M_EYE, (0.85, 0.55, 0.12) if not raptor else (0.78, 0.74, 0.18), 0.0), (M_PUPIL, (0.02, 0.02, 0.02), 0.0),
            (M_TONGUE, (0.72, 0.34, 0.34), 0.25), (M_FEATHER, c2 if raptor else c1, 0.6)])

    return Spec(m, bones, paint, voxel=0.025 if not raptor else 0.022, faces=8000, jaw_faces=900)


SPECS = {
    "theropod": lambda: theropod(False),
    "raptor": lambda: theropod(True),
}
