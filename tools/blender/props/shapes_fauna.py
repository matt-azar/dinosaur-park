"""Small animals drawn as props: the gulls (seabirds.zig) and the fishery's
fish (shoals.zig, also held in a jaw by wild_splash.zig).

Same conventions as shapes.py: game coordinates (x right, y up, z forward,
meters). Each builder takes `hi`: the detailed parts for the bake, or the
game mesh itself (spec "game"). Registered into shapes.PROPS.
"""

import math

import kit
import shapes
from kit import axis, math_node, mix, noise, ramp


# ---------------------------------------------------------------- surfaces

def _surface(name, material, at, normal, thick, nu, nv, solid=True):
    """A thin parametric sheet: at(u, v) -> game mid-surface point for u, v in
    [0, 1], thickened along the game vector `normal` by thick(u, v) to each
    side. solid=False makes a single sheet (a fin the shader shows from both
    sides)."""
    bm = kit.bmesh.new()
    N = kit.G(*normal)
    top, bottom = [], []
    for i in range(nu):
        u = i / (nu - 1)
        rt, rb = [], []
        for j in range(nv):
            v = j / (nv - 1)
            p = kit.G(*at(u, v))
            h = max(thick(u, v), 0.0006) if solid else 0.0
            rt.append(bm.verts.new(p + N * h))
            if solid:
                rb.append(bm.verts.new(p - N * h))
        top.append(rt)
        bottom.append(rb)
    for i in range(nu - 1):
        for j in range(nv - 1):
            bm.faces.new((top[i][j], top[i + 1][j], top[i + 1][j + 1], top[i][j + 1]))
            if solid:
                bm.faces.new((bottom[i][j], bottom[i][j + 1], bottom[i + 1][j + 1], bottom[i + 1][j]))
    if solid:
        ring = ([(i, 0) for i in range(nu)] + [(nu - 1, j) for j in range(1, nv)]
                + [(i, nv - 1) for i in range(nu - 2, -1, -1)] + [(0, j) for j in range(nv - 2, 0, -1)])
        for k in range(len(ring)):
            a, b = ring[k], ring[(k + 1) % len(ring)]
            bm.faces.new((top[a[0]][a[1]], top[b[0]][b[1]], bottom[b[0]][b[1]], bottom[a[0]][a[1]]))
    bmesh_ops = kit.bmesh.ops
    bmesh_ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._object(name, bm, material)


def _lerp(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def _path(points, t):
    """A point along a polyline of tuples, t in [0, 1] by segment count."""
    n = len(points) - 1
    k = min(int(t * n), n - 1)
    return _lerp(points[k], points[k + 1], t * n - k)


def _airfoil(peak):
    """Half thickness across the chord: round at the leading edge (v = 0),
    thin at the trailing edge."""
    return lambda u, v: peak * math.sin(math.pi * min(1.0, 0.06 + 0.94 * v) ** 0.55) * (1.0 - 0.35 * u)


def _game_y(nodes, links, co):
    return axis(nodes, links, co, 2)


def _game_z(nodes, links, co):
    return math_node(nodes, links, "MULTIPLY", axis(nodes, links, co, 1), -1.0)


def _between(nodes, links, x, a, b):
    """1 where a < x < b, else 0."""
    return math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", x, a),
                     math_node(nodes, links, "LESS_THAN", x, b))


# ---------------------------------------------------------------- gull

WHITE = 0xf3f1ea
MANTLE = 0xa6b0b6
WINGTIP = 0x24272d


def _plumage(nodes, links, co):
    """White body with the gray mantle over the back."""
    fine = noise(nodes, links, co, 180.0, 3.0)
    col = ramp(nodes, links, fine, [(0.3, 0xe6e3da), (0.7, WHITE)])
    y = _game_y(nodes, links, co)
    z = _game_z(nodes, links, co)
    back = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "MULTIPLY_ADD", y, 40.0, -1.6, clamp=True),
                     _between(nodes, links, z, -0.24, 0.16))
    gray = ramp(nodes, links, fine, [(0.3, 0x98a2a8), (0.7, MANTLE)])
    return mix(nodes, links, col, gray, back)


def _head(nodes, links, co):
    fine = noise(nodes, links, co, 160.0, 3.0)
    col = ramp(nodes, links, fine, [(0.3, 0xe9e6de), (0.7, WHITE)])
    # Faint gray streaks behind the eye.
    streak = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, shapes._scaled(nodes, links, co, (60.0, 12.0, 60.0)), 1.0, 2.0), 0.62)
    return mix(nodes, links, col, ramp(nodes, links, fine, [(0.0, 0xc4c6c4)]), math_node(nodes, links, "MULTIPLY", streak, 0.5))


def _beak(nodes, links, co):
    """Yellow bill with the red spot near the tip of the lower mandible."""
    col = ramp(nodes, links, noise(nodes, links, co, 90.0, 2.0), [(0.3, 0xd99a2a), (0.7, 0xeeb94a)])
    z = _game_z(nodes, links, co)
    y = _game_y(nodes, links, co)
    spot = math_node(nodes, links, "MULTIPLY", _between(nodes, links, z, 0.395, 0.435), math_node(nodes, links, "LESS_THAN", y, 0.043))
    return mix(nodes, links, col, ramp(nodes, links, z, [(0.0, 0xc4352a)]), spot)


def _wing_paint(tip_from):
    """Gray above and white below, a white trailing edge and (past tip_from
    along the part's x) black tips with white mirrors."""
    def paint(nodes, links, co):
        x = axis(nodes, links, co, 0)
        y = _game_y(nodes, links, co)
        z = _game_z(nodes, links, co)
        fine = noise(nodes, links, co, 140.0, 3.0)
        # Feather vanes: soft lines across the chord.
        vanes = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", x, 150.0))
        vanes = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", vanes, 0.82), 0.12)
        top = ramp(nodes, links, fine, [(0.3, 0x9aa4aa), (0.7, MANTLE)])
        under = ramp(nodes, links, fine, [(0.3, 0xe2e1dc), (0.7, WHITE)])
        upper = math_node(nodes, links, "GREATER_THAN", y, 0.0)
        col = mix(nodes, links, under, top, upper)
        col = mix(nodes, links, col, ramp(nodes, links, fine, [(0.0, 0x6f7880)]), vanes)
        # The white trailing edge: the last few centimeters of the chord.
        edge = math_node(nodes, links, "LESS_THAN", math_node(nodes, links, "ADD", z, math_node(nodes, links, "MULTIPLY", x, 0.12)), -0.105 if tip_from > 1 else -0.16)
        col = mix(nodes, links, col, under, math_node(nodes, links, "MULTIPLY", edge, 0.85))
        if tip_from < 1:
            black = math_node(nodes, links, "MULTIPLY_ADD", x, 18.0, -18.0 * tip_from, clamp=True)
            tip = ramp(nodes, links, fine, [(0.3, 0x1c1f24), (0.7, WINGTIP)])
            under_tip = ramp(nodes, links, fine, [(0.3, 0x30333a), (0.7, 0x41444b)])
            col = mix(nodes, links, col, mix(nodes, links, under_tip, tip, upper), black)
            # Two white mirrors near the tip.
            for cx, cz, r in ((0.40, -0.12, 0.028), (0.33, -0.17, 0.02)):
                dx = math_node(nodes, links, "SUBTRACT", x, cx)
                dz = math_node(nodes, links, "SUBTRACT", z, cz)
                d = math_node(nodes, links, "SQRT", math_node(nodes, links, "ADD", math_node(nodes, links, "MULTIPLY", dx, dx), math_node(nodes, links, "MULTIPLY", dz, dz)))
                col = mix(nodes, links, col, under, math_node(nodes, links, "LESS_THAN", d, r))
        return col
    return paint


def gull_body(hi=True):
    """The body in seabirds.zig's bird frame (its units are drawn at 0.75):
    rump at z -0.27, neck at 0.19, head at 0.3 and the bill to 0.47, tail fan
    to -0.43. The wings hinge at x +-0.045, y 0.034."""
    plum = kit.material("plumage", _plumage, 0.8)
    head_m = kit.material("head", _head, 0.8)
    beak_m = kit.material("beak", _beak, 0.4)
    eye_m = kit.material("eye", shapes._flat_noise(0x111111, 0x231f1a, 80.0), 0.2)
    s = 3 if hi else 2
    body = kit.blob("body", plum, (0, 0.0, -0.02), (0.17, 0.15, 0.52), rough=0.02 if hi else 0.0, subdiv=s, seed=4,
                    squash=lambda g: 1.0 - 0.18 * max(0.0, -g.z) * (1 - abs(g.y)) + 0.04 * g.y)
    head = kit.blob("head", head_m, (0, 0.06, 0.27), (0.11, 0.11, 0.15), rough=0.01 if hi else 0.0, subdiv=s, seed=5,
                    squash=lambda g: 1.0 + 0.06 * g.y)
    beak = kit.tube("beak", beak_m, (0, 0.05, 0.33), (0, 0.04, 0.46), 0.02, 0.006, sides=8 if hi else 5, rings=4 if hi else 1,
                    bend=lambda t: (0, -0.012 * t * t, 0))
    tail = _surface("tail", plum, lambda u, v: (0.13 * (2 * v - 1) * (0.25 + 0.75 * u), 0.01 - 0.02 * u, -0.18 - 0.25 * u + 0.02 * abs(2 * v - 1) * u),
                    (0, 1, 0), lambda u, v: 0.012 * (1 - 0.7 * u), 6 if hi else 2, 7 if hi else 3)
    neck = kit.tube("neck", head_m, (0, 0.012, 0.12), (0, 0.05, 0.25), 0.062, 0.048, sides=10 if hi else 6, rings=3 if hi else 1)
    parts = [body, neck, head, beak, tail]
    if hi:
        for side in (-1, 1):
            parts.append(kit.blob(f"eye{side}", eye_m, (side * 0.047, 0.075, 0.3), (0.016, 0.016, 0.016), rough=0.0, subdiv=2))
    for p in parts:
        kit.settle(p)
    if hi:
        for p in (body, head):
            kit.displace(p, 0.0015, 0.01, levels=1)
    return parts


# The arm hinges at the shoulder (origin) and reaches the wrist at x 0.448;
# seabirds.zig turns it by the beat plus 0.107 rad. Its mid-surface is y 0.
ARM_LEAD = [(-0.05, 0.135), (0.2, 0.158), (0.448, 0.17)]
ARM_TRAIL = [(-0.05, -0.14), (0.2, -0.13), (0.448, -0.115)]
# The hand from the wrist (origin), turned by its own angle less 0.149 rad:
# leading edge sweeping back to the tip, primaries along the trailing edge.
HAND_LEAD = [(-0.02, 0.17), (0.12, 0.12), (0.28, 0.026), (0.464, -0.205)]
HAND_TRAIL = [(-0.02, -0.115), (0.12, -0.14), (0.28, -0.173), (0.414, -0.246)]


def _wing(name, mat, lead, trail, peak, hi):
    def at(u, v):
        a = _path(lead, u)
        b = _path(trail, u)
        x = a[0] + (b[0] - a[0]) * v
        z = a[1] + (b[1] - a[1]) * v
        # A little camber: the mid-chord stands a few millimeters high.
        return (x, 0.006 * math.sin(math.pi * v) * (1 - u), z)
    return _surface(name, mat, at, (0, 1, 0), _airfoil(peak), 10 if hi else 3, 10 if hi else 4)


def gull_arm(hi=True):
    m = kit.material("arm", _wing_paint(9.0), 0.8)
    w = _wing("arm", m, ARM_LEAD, ARM_TRAIL, 0.014, hi)
    if hi:
        kit.displace(w, 0.0008, 0.006, levels=1)
    return [w]


def gull_hand(hi=True):
    m = kit.material("hand", _wing_paint(0.24), 0.8)
    w = _wing("hand", m, HAND_LEAD, HAND_TRAIL, 0.009, hi)
    if hi:
        kit.displace(w, 0.0008, 0.006, levels=1)
    return [w]


# ---------------------------------------------------------------- fish

# The code fish's cross sections (shoals.zig): z, midline height, half
# width, half height. The model keeps the same frame: snout +z at 0.5, the
# fork to -0.54, so the swimming shader bends it the same way.
SECTIONS = [
    (0.50, -0.012, 0.004, 0.004),
    (0.455, -0.009, 0.042, 0.039),
    (0.345, 0.004, 0.081, 0.093),
    (0.235, 0.009, 0.100, 0.123),
    (0.065, 0.012, 0.106, 0.132),
    (-0.135, 0.009, 0.076, 0.098),
    (-0.310, 0.001, 0.031, 0.043),
    (-0.37, 0.0, 0.012, 0.022),
]


def _section(z):
    """The cross section at z, by a smooth step between the stations."""
    s = SECTIONS
    if z >= s[0][0]:
        return s[0]
    for a, b in zip(s, s[1:]):
        if b[0] <= z <= a[0]:
            t = (a[0] - z) / (a[0] - b[0])
            t = t * t * (3 - 2 * t)
            return tuple(x + (y - x) * t for x, y in zip(a, b))
    return s[-1]


def _fish_body(name, mat, hi):
    bm = kit.bmesh.new()
    sides = 24 if hi else 10
    zs = ([0.5 - 0.87 * k / 40 for k in range(41)] if hi else [0.5, 0.455, 0.40, 0.33, 0.235, 0.12, -0.02, -0.135, -0.24, -0.31, -0.37])
    rings = []
    for z in zs:
        _, mid, w, h = _section(z)
        if z >= 0.5 or z <= -0.37:
            rings.append([bm.verts.new(kit.G(0, mid, z))])
            continue
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            sa, ca = math.sin(a), math.cos(a)
            # Fuller below the lateral line, a narrow keel along the back.
            x = w * math.copysign(abs(sa) ** 0.85, sa)
            y = mid + h * ca * (0.96 if ca > 0 else 1.0)
            ring.append(bm.verts.new(kit.G(x, y, z)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(sides):
            k2 = (k + 1) % sides
            if len(a) == 1:
                bm.faces.new((a[0], b[k2], b[k]))
            elif len(b) == 1:
                bm.faces.new((a[k], a[k2], b[0]))
            else:
                bm.faces.new((a[k], a[k2], b[k2], b[k]))
    kit.bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._object(name, bm, mat)


def _scales(nodes, links, co):
    """Dark olive-teal back with black spots and faint parr bars, a coppery
    band along the side, a silver flank and a cream belly."""
    y = _game_y(nodes, links, co)
    z = _game_z(nodes, links, co)
    t = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "SUBTRACT", z, 0.06), 2.0)
    h = math_node(nodes, links, "MAXIMUM", math_node(nodes, links, "MULTIPLY_ADD", math_node(nodes, links, "MULTIPLY", t, t), -0.135, 0.135), 0.03)
    v = math_node(nodes, links, "DIVIDE", math_node(nodes, links, "SUBTRACT", y, 0.01), h)
    k = math_node(nodes, links, "MULTIPLY_ADD", v, 0.5, 0.5, clamp=True)
    fine = noise(nodes, links, co, 220.0, 3.0)
    wobble = math_node(nodes, links, "MULTIPLY_ADD", noise(nodes, links, co, 30.0, 2.0), 0.12, -0.06)
    k = math_node(nodes, links, "ADD", k, wobble, clamp=True)
    col = ramp(nodes, links, k, [(0.0, 0xeae0c8), (0.24, 0xdccfae), (0.36, 0xb9c2bc), (0.47, 0xb98a4e),
                                 (0.55, 0x7f9a80), (0.68, 0x3f7f6d), (0.84, 0x2d5050), (1.0, 0x1f3f3c)])
    col = mix(nodes, links, col, ramp(nodes, links, fine, [(0.0, 0x000000), (1.0, 0xffffff)]), 0.06, "OVERLAY")
    # Parr bars on the upper flank.
    bars = math_node(nodes, links, "GREATER_THAN", math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", z, 42.0)), 0.55)
    flank = _between(nodes, links, k, 0.5, 0.8)
    col = mix(nodes, links, col, ramp(nodes, links, k, [(0.0, 0x2d4c48)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "MULTIPLY", bars, flank), 0.3))
    # Black spots over the back and the upper flank.
    spots = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 55.0, 1.0), 0.66)
    upper = math_node(nodes, links, "GREATER_THAN", k, 0.52)
    col = mix(nodes, links, col, ramp(nodes, links, k, [(0.0, 0x1d1915)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "MULTIPLY", spots, upper), 0.75))
    # The gill cover's edge.
    gill = _between(nodes, links, math_node(nodes, links, "ADD", z, math_node(nodes, links, "MULTIPLY", y, 0.25)), 0.255, 0.265)
    return mix(nodes, links, col, ramp(nodes, links, k, [(0.0, 0x2a3a36)]), math_node(nodes, links, "MULTIPLY", gill, 0.6))


def _fin(nodes, links, co):
    """Copper-brown fin with dark rays."""
    rays = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, shapes._scaled(nodes, links, co, (90.0, 6.0, 90.0)), 1.0, 2.0), 0.55)
    col = ramp(nodes, links, noise(nodes, links, co, 40.0, 3.0), [(0.3, 0x7f4e38), (0.7, 0xb38545)])
    spots = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 70.0, 1.0), 0.68)
    col = mix(nodes, links, col, ramp(nodes, links, rays, [(0.0, 0x4a3226)]), math_node(nodes, links, "MULTIPLY", rays, 0.35))
    return mix(nodes, links, col, ramp(nodes, links, rays, [(0.0, 0x1d1915)]), math_node(nodes, links, "MULTIPLY", spots, 0.6))


def _back_y(z):
    _, mid, _, h = _section(z)
    return mid + h


def _belly_y(z):
    _, mid, _, h = _section(z)
    return mid - h


def fish(hi=True):
    """A trout-like fish about a meter long (shoals.zig's frame): body,
    forked tail, dorsal and anal fins, paired pectoral and pelvic fins."""
    skin = kit.material("scales", _scales, 0.35)
    fin_m = kit.material("fin", _fin, 0.6)
    n = 8 if hi else 3
    t = (lambda u, v: 0.0025 * (1 - 0.6 * v)) if hi else (lambda u, v: 0.0)
    solid = hi
    parts = [_fish_body("body", skin, hi)]

    def caudal(u, v):
        # u from the stock back to the fork, v from the upper lobe to the lower.
        s = 2 * v - 1
        z0 = -0.29 - 0.03 * abs(s)
        z1 = -0.445 - 0.095 * abs(s) ** 0.8
        return (0.0, s * (0.03 + 0.125 * u), z0 + (z1 - z0) * u)
    parts.append(_surface("caudal", fin_m, caudal, (1, 0, 0), t, n, n + 1, solid))

    dorsal_base = [(z, _back_y(z) - 0.012) for z in (0.11, 0.03, -0.05, -0.16)]
    dorsal_edge = [(0.105, 0.135), (0.0, 0.214), (-0.045, 0.223), (-0.11, 0.165), (-0.165, 0.085)]
    parts.append(_surface("dorsal", fin_m, lambda u, v: (0.0, *reversed(_lerp(_path(dorsal_base, u), _path(dorsal_edge, u), v))),
                          (1, 0, 0), t, n, 3 if not hi else n, solid))
    anal_base = [(z, _belly_y(z) + 0.012) for z in (-0.15, -0.21, -0.265)]
    anal_edge = [(-0.155, -0.075), (-0.24, -0.126), (-0.275, -0.05)]
    parts.append(_surface("anal", fin_m, lambda u, v: (0.0, *reversed(_lerp(_path(anal_base, u), _path(anal_edge, u), v))),
                          (1, 0, 0), t, n if hi else 2, n if hi else 2, solid))
    for s in (-1, 1):
        pect_lead = [(s * 0.088, -0.03, 0.232), (s * 0.13, -0.05, 0.15), (s * 0.163, -0.101, 0.046)]
        pect_trail = [(s * 0.08, -0.07, 0.2), (s * 0.11, -0.09, 0.12), (s * 0.15, -0.11, 0.05)]
        parts.append(_surface(f"pect{s}", fin_m, lambda u, v, a=pect_lead, b=pect_trail: _lerp(_path(a, u), _path(b, u), v),
                              (0.4, 1, 0), t, n if hi else 3, n if hi else 2, solid))
        pel_lead = [(s * 0.04, -0.1, -0.005), (s * 0.084, -0.153, -0.119)]
        pel_trail = [(s * 0.035, -0.092, -0.09), (s * 0.07, -0.14, -0.125)]
        parts.append(_surface(f"pelvic{s}", fin_m, lambda u, v, a=pel_lead, b=pel_trail: _lerp(_path(a, u), _path(b, u), v),
                              (0.4, 1, 0), t, n if hi else 2, n if hi else 2, solid))
    if hi:
        iris = kit.material("iris", shapes._flat_noise(0xb0893f, 0xc68a2e, 90.0), 0.3)
        pupil = kit.material("pupil", shapes._flat_noise(0x0e0c0a, 0x2b231d, 90.0), 0.15)
        for s in (-1, 1):
            parts.append(kit.blob(f"iris{s}", iris, (s * 0.08, 0.03, 0.366), (0.016, 0.05, 0.05), rough=0.0, subdiv=2))
            parts.append(kit.blob(f"pupil{s}", pupil, (s * 0.087, 0.03, 0.368), (0.01, 0.026, 0.026), rough=0.0, subdiv=2))
        mouth = kit.material("mouth", shapes._flat_noise(0x1d1915, 0x2b231d, 90.0), 0.4)
        parts.append(kit.tube("mouth", mouth, (-0.045, -0.012, 0.455), (0.045, -0.012, 0.455), 0.004, 0.004, sides=6))
    for p in parts:
        kit.settle(p)
    if hi:
        kit.displace(parts[0], 0.0008, 0.005, levels=1)
    return parts


def _game(builder):
    return lambda: builder(False)


shapes.PROPS.update({
    "gull_body": {"build": gull_body, "game": _game(gull_body), "tris": 200, "size": 256, "sharp": 80, "ray": 0.015, "ao": 0.3,
                  "ground": False, "roughness": 0.8, "view": (0.9, 25)},
    "gull_arm": {"build": gull_arm, "game": _game(gull_arm), "tris": 40, "size": 128, "sharp": 80, "ray": 0.015, "ao": 0.15,
                 "ground": False, "roughness": 0.8, "view": (0.9, 50)},
    "gull_hand": {"build": gull_hand, "game": _game(gull_hand), "tris": 40, "size": 128, "sharp": 80, "ray": 0.015, "ao": 0.15,
                  "ground": False, "roughness": 0.8, "view": (0.9, 50)},
    "fishery_fish": {"build": fish, "game": _game(fish), "tris": 260, "size": 256, "sharp": 80, "ray": 0.016, "ao": 0.25,
                     "ground": False, "roughness": 0.35, "double": True, "view": (0.8, 30)},
})
