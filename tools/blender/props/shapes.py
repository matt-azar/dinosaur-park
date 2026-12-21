"""The props, in game coordinates (x right, y up, z forward, meters).

Each entry: build() -> detailed parts, tris (game mesh budget), size (texture
pixels), and optional ground (occlusion from the ground), ao (share of
occlusion in the color), double, roughness, sharp (hard-edge angle), view
(preview distance factor and elevation).
"""

import math
import random

import kit
from kit import axis, math_node, mix, noise, radial, ramp


# ---------------------------------------------------------------- fruit

def _fruit(skin, blush):
    def body(nodes, links, co):
        height = axis(nodes, links, co, 2)  # Blender z = game up
        side = axis(nodes, links, co, 0)
        f = math_node(nodes, links, "MULTIPLY_ADD", height, 5.0, 0.5)
        f = math_node(nodes, links, "ADD", f, math_node(nodes, links, "MULTIPLY", side, 3.0), clamp=True)
        n = noise(nodes, links, co, 22.0, 3.0)
        base = ramp(nodes, links, n, [(0.3, skin[0]), (0.7, skin[1])])
        red = ramp(nodes, links, noise(nodes, links, co, 9.0, 2.0), [(0.35, blush[0]), (0.7, blush[1])])
        col = mix(nodes, links, base, red, f)
        # Fine pale lenticels.
        dots = noise(nodes, links, co, 260.0, 1.0)
        dots = math_node(nodes, links, "GREATER_THAN", dots, 0.7)
        dots = math_node(nodes, links, "MULTIPLY", dots, 0.35)
        return mix(nodes, links, col, ramp(nodes, links, dots, [(0, 0xf3e3a0)]), dots)
    return body


def _leaf(nodes, links, co):
    n = noise(nodes, links, co, 30.0, 4.0)
    return ramp(nodes, links, n, [(0.3, 0x2f5a25), (0.55, 0x4b7a30), (0.8, 0x6d8f45)])


def _bark(dark, light, scale=40.0):
    def paint(nodes, links, co):
        n = noise(nodes, links, co, scale, 6.0, 0.6, 1.5)
        return ramp(nodes, links, n, [(0.35, dark), (0.65, light)])
    return paint


def fruit(skin, blush):
    def build():
        body_m = kit.material("skin", _fruit(skin, blush), 0.45)
        # A mango-like drupe: broad shoulders, narrower curved tip.
        body = kit.blob("body", body_m, (0, 0, 0), (0.15, 0.19, 0.135), rough=0.02, subdiv=3, seed=1,
                        squash=lambda g: 1.0 - 0.1 * g.y + 0.06 * max(0.0, -g.y) * g.x)
        kit.displace(body, 0.0015, 0.008, levels=1)
        stalk = kit.tube("stalk", kit.material("stalk", _bark(0x3d2a17, 0x6a4a2a, 90)), (0, 0.08, 0), (0.012, 0.175, -0.004),
                         0.008, 0.006, sides=6, rings=3, bend=lambda t: (0.01 * math.sin(t * 3), 0, 0))
        leaf = kit.sheet("leaf", kit.material("leaf", _leaf, 0.55),
                         [(0.01, 0.165, 0.0), (0.05, 0.18, 0.015), (0.1, 0.175, 0.03), (0.15, 0.15, 0.035), (0.19, 0.11, 0.03)],
                         0.06)
        return [body, stalk, leaf]
    return build


# ---------------------------------------------------------------- props

PROPS = {
    "forage_fruit_a": {"build": fruit((0xd99a2b, 0xf0c040), (0xc8431f, 0xe0602a)), "tris": 260, "size": 256, "sharp": 80, "ray": 0.003,
                       "ground": False, "ao": 0.25, "roughness": 0.5, "view": (0.8, 20)},
    "forage_fruit_b": {"build": fruit((0x9fae3a, 0xd8c048), (0xe08a2a, 0xf0a838)), "tris": 260, "size": 256, "sharp": 80, "ray": 0.003,
                       "ground": False, "ao": 0.25, "roughness": 0.5, "view": (0.8, 20)},
}


# ---------------------------------------------------------------- campfire

def _stone(nodes, links, co, soot=True):
    n = noise(nodes, links, co, 14.0, 6.0, 0.6)
    base = ramp(nodes, links, n, [(0.3, 0x6c675b), (0.5, 0x8a8375), (0.72, 0xa49b88)])
    lichen = noise(nodes, links, co, 6.0, 3.0)
    lichen = math_node(nodes, links, "GREATER_THAN", lichen, 0.64)
    base = mix(nodes, links, base, ramp(nodes, links, noise(nodes, links, co, 30.0), [(0.4, 0x8a8a5a), (0.7, 0xa8a070)]), math_node(nodes, links, "MULTIPLY", lichen, 0.35))
    if not soot:
        return base
    # Soot on the side that faces the fire and on the top.
    r = radial(nodes, links, co)
    inner = math_node(nodes, links, "MULTIPLY_ADD", r, -7.0, 3.3)
    inner = math_node(nodes, links, "MINIMUM", math_node(nodes, links, "MAXIMUM", inner, 0.0), 0.85)
    return mix(nodes, links, base, ramp(nodes, links, noise(nodes, links, co, 40.0), [(0.3, 0x1d1a18), (0.7, 0x3a3430)]), inner)


def _ash(lit):
    def paint(nodes, links, co):
        r = radial(nodes, links, co)
        n = noise(nodes, links, co, 18.0, 6.0, 0.65)
        ash = ramp(nodes, links, n, [(0.3, 0x55504b), (0.55, 0x8c867e), (0.75, 0xb8b2a8)] if not lit else [(0.3, 0x2a2420), (0.5, 0x5a534c), (0.75, 0x958d82)])
        dirt = ramp(nodes, links, noise(nodes, links, co, 12.0, 4.0), [(0.3, 0x4e3b28), (0.7, 0x6e563a)])
        edge = math_node(nodes, links, "MULTIPLY_ADD", r, 4.0, -1.2, clamp=True)
        col = mix(nodes, links, ash, dirt, edge)
        if lit:
            glow = noise(nodes, links, co, 26.0, 2.0)
            glow = math_node(nodes, links, "GREATER_THAN", glow, 0.62)
            near = math_node(nodes, links, "MULTIPLY_ADD", r, -5.0, 1.2, clamp=True)
            col = mix(nodes, links, col, ramp(nodes, links, glow, [(0, 0xff6a1a)]), math_node(nodes, links, "MULTIPLY", glow, near))
        return col
    return paint


def _log(char_from):
    """Bark that chars to black toward the fire (radius below char_from)."""
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 34.0, 6.0, 0.62, 2.0)
        bark = ramp(nodes, links, n, [(0.35, 0x3e2a1a), (0.5, 0x5c4129), (0.68, 0x7a5b3a)])
        r = radial(nodes, links, co)
        burnt = math_node(nodes, links, "MULTIPLY_ADD", r, -1.0 / max(char_from, 0.01), 1.35, clamp=True)
        coal = ramp(nodes, links, noise(nodes, links, co, 60.0, 3.0), [(0.4, 0x141110), (0.6, 0x2b2622), (0.8, 0x6b6660)])
        return mix(nodes, links, bark, coal, burnt)
    return paint


def campfire(lit):
    def build():
        rng = random.Random(7)
        parts = []
        bed = kit.blob("bed", kit.material("ash", _ash(lit), 0.95), (0, 0.012, 0), (1.0, 0.06, 1.0), rough=0.12, subdiv=4, seed=3)
        kit.displace(bed, 0.012, 0.06)
        parts.append(bed)
        stone_m = kit.material("stone", _stone, 0.85)
        for i in range(10):
            a = i * 2 * math.pi / 10 + rng.uniform(-0.12, 0.12)
            r = 0.47 + rng.uniform(-0.03, 0.03)
            sz = (0.24 + rng.uniform(-0.04, 0.05), 0.16 + rng.uniform(-0.03, 0.04), 0.19 + rng.uniform(-0.03, 0.04))
            st = kit.blob(f"stone{i}", stone_m, (math.sin(a) * r, sz[1] * 0.36, math.cos(a) * r), sz, yaw=a, rough=0.1, subdiv=3, seed=i, facets=5)
            # The soot reads the distance from the fire's center.
            kit.settle(st)
            kit.displace(st, 0.014, 0.05)
            parts.append(st)
        log_m = kit.material("log", _log(0.22 if lit else 0.6), 0.9)
        if lit:
            # A low teepee of five sticks over the coals.
            for i in range(5):
                a = i * 2 * math.pi / 5 + 0.3
                lo = (math.sin(a) * 0.36, 0.04, math.cos(a) * 0.36)
                hi = (math.sin(a + 0.4) * 0.05, 0.3 + 0.03 * (i % 2), math.cos(a + 0.4) * 0.05)
                lg = kit.tube(f"log{i}", log_m, lo, hi, 0.042, 0.03, sides=8, rings=3,
                              bend=lambda t, k=i: (0.012 * math.sin(t * 4 + k), 0, 0.01 * math.cos(t * 3 + k)))
                kit.displace(lg, 0.005, 0.015, levels=1)
                parts.append(lg)
        else:
            # Burnt-down ends lying in the ash.
            for i in range(4):
                a = i * math.pi / 4 + 0.2
                lo = (math.sin(a) * 0.3, 0.035, math.cos(a) * 0.3)
                hi = (math.sin(a) * 0.08 + 0.03, 0.05, math.cos(a) * 0.08)
                lg = kit.tube(f"log{i}", log_m, lo, hi, 0.04, 0.03, sides=7, rings=2)
                kit.displace(lg, 0.006, 0.015, levels=1)
                parts.append(lg)
        return parts
    return build


# ---------------------------------------------------------------- pack

def _canvas(base):
    def paint(nodes, links, co):
        weave = noise(nodes, links, co, 400.0, 1.0)
        stain = noise(nodes, links, co, 8.0, 4.0)
        col = ramp(nodes, links, stain, [(0.3, base[0]), (0.7, base[1])])
        return mix(nodes, links, col, ramp(nodes, links, weave, [(0.3, 0x1a1a10), (0.7, 0xffffff)]), 0.06)
    return paint


def _leather(nodes, links, co):
    return ramp(nodes, links, noise(nodes, links, co, 50.0, 5.0), [(0.35, 0x3a2416), (0.65, 0x5a3a22)])


def _roll(nodes, links, co):
    band = axis(nodes, links, co, 0)
    stripes = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", band, 30.0))
    stripes = math_node(nodes, links, "GREATER_THAN", stripes, 0.82)
    wool = ramp(nodes, links, noise(nodes, links, co, 60.0, 3.0), [(0.35, 0x4f5c63), (0.65, 0x6e7c82)])
    return mix(nodes, links, wool, ramp(nodes, links, stripes, [(0, 0x8e2f22)]), stripes)


def pack():
    parts = []
    canvas = kit.material("canvas", _canvas((0x6b6a43, 0x878552)), 0.9)
    leather = kit.material("leather", _leather, 0.7)
    body = kit.rounded_box("body", canvas, (0, 0.13, 0.03), (0.4, 0.26, 0.3), radius=0.07, segments=3, sag=0.02)
    kit.displace(body, 0.004, 0.03, levels=1)
    parts.append(body)
    flap = kit.rounded_box("flap", canvas, (0, 0.252, -0.04), (0.38, 0.035, 0.22), radius=0.016, segments=2)
    parts.append(flap)
    pocket = kit.rounded_box("pocket", canvas, (0, 0.1, -0.13), (0.24, 0.13, 0.06), radius=0.025, segments=2)
    parts.append(pocket)
    for i, x in enumerate((-0.1, 0.1)):
        parts.append(kit.rounded_box(f"strap{i}", leather, (x, 0.2, -0.105), (0.035, 0.12, 0.012), radius=0.004, segments=1))
        parts.append(kit.rounded_box(f"top{i}", leather, (x, 0.273, -0.02), (0.035, 0.008, 0.2), radius=0.003, segments=1))
        parts.append(kit.tube(f"buckle{i}", kit.material("brass", lambda n, l, c: ramp(n, l, noise(n, l, c, 80.0), [(0.4, 0x8a7238), (0.7, 0xb8994a)]), 0.4),
                              (x - 0.022, 0.15, -0.114), (x + 0.022, 0.15, -0.114), 0.006, 0.006, sides=6))
    roll_m = kit.material("roll", _roll, 0.95)
    roll = kit.tube("roll", roll_m, (-0.3, 0.064, -0.27), (0.3, 0.064, -0.27), 0.062, 0.062, sides=12, rings=6,
                    bend=lambda t: (0, 0.004 * math.sin(t * 9), 0))
    kit.displace(roll, 0.003, 0.02, levels=1)
    parts.append(roll)
    for i, x in enumerate((-0.19, 0.19)):
        parts.append(kit.tube(f"tie{i}", leather, (x - 0.012, 0.064, -0.27), (x + 0.012, 0.064, -0.27), 0.067, 0.067, sides=12))
    return parts


# ---------------------------------------------------------------- mission cairn and pole

def _paint_pole(nodes, links, co):
    n = noise(nodes, links, co, 25.0, 4.0)
    return ramp(nodes, links, n, [(0.3, 0xa9aba4), (0.55, 0xd4d5cd), (0.8, 0xe8e6dc)])


def _gold(nodes, links, co):
    return ramp(nodes, links, noise(nodes, links, co, 40.0, 3.0), [(0.35, 0xb07d1a), (0.65, 0xe0aa38)])


def cairn():
    rng = random.Random(11)
    parts = []
    stone_m = kit.material("stone", lambda n, l, c: _stone(n, l, c, soot=False), 0.9)
    k = 0
    for ring, (count, r, y, s) in enumerate(((7, 0.44, 0.13, 0.5), (5, 0.22, 0.38, 0.36), (3, 0.1, 0.58, 0.26))):
        for i in range(count):
            a = i * 2 * math.pi / count + ring * 0.5 + rng.uniform(-0.15, 0.15)
            sz = (s * rng.uniform(0.85, 1.1), s * rng.uniform(0.6, 0.8), s * rng.uniform(0.8, 1.05))
            st = kit.blob(f"stone{k}", stone_m, (math.sin(a) * r, y + rng.uniform(-0.03, 0.03), math.cos(a) * r), sz,
                          yaw=a + rng.uniform(-0.4, 0.4), rough=0.1, subdiv=3, seed=k, facets=5)
            kit.displace(st, 0.02, 0.08)
            parts.append(st)
            k += 1
    pole_m = kit.material("pole", _paint_pole, 0.5)
    parts.append(kit.tube("pole", pole_m, (0, 0.0, 0), (0, 7.0, 0), 0.034, 0.024, sides=8, rings=4))
    parts.append(kit.blob("finial", kit.material("gold", _gold, 0.35), (0, 7.08, 0), (0.2, 0.16, 0.2), rough=0.0, subdiv=2, seed=0))
    # A collar where the flag's halyard is tied.
    parts.append(kit.tube("collar", pole_m, (0, 6.84, 0), (0, 6.9, 0), 0.034, 0.034, sides=8))
    return parts


PROPS.update({
    "campfire": {"build": campfire(True), "tris": 1000, "sharp": 55, "size": 512, "ao": 0.6, "view": (0.9, 35)},
    "campfire_ashes": {"build": campfire(False), "tris": 900, "sharp": 55, "size": 512, "ao": 0.6, "view": (0.9, 35)},
    "camp_pack": {"build": pack, "tris": 700, "size": 512, "ao": 0.5, "ray": 0.01, "sharp": 60, "view": (0.9, 30)},
    "mission_cairn": {"build": cairn, "tris": 1000, "size": 512, "ao": 0.55, "ray": 0.03, "sharp": 55, "view": (0.25, 20)},
})


# ---------------------------------------------------------------- batch 2 helpers

def _scaled(nodes, links, co, scale):
    """The coordinate stretched per axis (Blender axes): grain and streaks."""
    v = nodes.new("ShaderNodeVectorMath")
    v.operation = "MULTIPLY"
    links.new(co, v.inputs[0])
    v.inputs[1].default_value = scale
    return v.outputs[0]


def _stripes(dark, light, scale=14.0, share=0.0):
    """Diagonal hazard stripes across x + y (Blender axes)."""
    def paint(nodes, links, co):
        x = axis(nodes, links, co, 0)
        y = axis(nodes, links, co, 1)
        z = axis(nodes, links, co, 2)
        d = math_node(nodes, links, "ADD", math_node(nodes, links, "ADD", x, y), z)
        s = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", d, scale))
        s = math_node(nodes, links, "GREATER_THAN", s, share)
        wear = noise(nodes, links, co, 30.0, 5.0)
        base = mix(nodes, links, ramp(nodes, links, wear, [(0.3, dark[0]), (0.7, dark[1])]), ramp(nodes, links, wear, [(0.3, light[0]), (0.7, light[1])]), s)
        chips = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 70.0, 3.0), 0.68)
        return mix(nodes, links, base, ramp(nodes, links, wear, [(0.3, 0x5a5248), (0.7, 0x7a7064)]), math_node(nodes, links, "MULTIPLY", chips, 0.7))
    return paint


def _painted_steel(base, rust=0.6):
    """Painted steel with chipped edges and a little rust."""
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 18.0, 4.0)
        col = ramp(nodes, links, n, [(0.3, base[0]), (0.7, base[1])])
        chips = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 55.0, 4.0, 0.6), rust)
        rusty = ramp(nodes, links, noise(nodes, links, co, 90.0, 3.0), [(0.35, 0x5a3420), (0.65, 0x8a5430)])
        streak = noise(nodes, links, _scaled(nodes, links, co, (30.0, 30.0, 3.0)), 1.0, 3.0)
        streak = math_node(nodes, links, "GREATER_THAN", streak, 0.66)
        col = mix(nodes, links, col, rusty, math_node(nodes, links, "MULTIPLY", streak, 0.35))
        return mix(nodes, links, col, rusty, chips)
    return paint


def _weathered_wood(nodes, links, co):
    """Sun-bleached dead wood: gray, streaked along the grain, dark cracks,
    a little moss low down."""
    grain = _scaled(nodes, links, co, (45.0, 45.0, 4.0))
    n = noise(nodes, links, grain, 1.0, 6.0, 0.6)
    wood = ramp(nodes, links, n, [(0.3, 0x625a50), (0.5, 0x8e857a), (0.7, 0xb3aa9c)])
    crack = noise(nodes, links, _scaled(nodes, links, co, (90.0, 90.0, 6.0)), 1.0, 2.0)
    crack = math_node(nodes, links, "LESS_THAN", crack, 0.3)
    wood = mix(nodes, links, wood, ramp(nodes, links, n, [(0.0, 0x2f2a24)]), math_node(nodes, links, "MULTIPLY", crack, 0.8))
    up = axis(nodes, links, co, 2)
    low = math_node(nodes, links, "MULTIPLY_ADD", up, -9.0, 0.9, clamp=True)
    moss = ramp(nodes, links, noise(nodes, links, co, 40.0, 4.0), [(0.35, 0x4a4a2c), (0.65, 0x6b6a3a)])
    return mix(nodes, links, wood, moss, math_node(nodes, links, "MULTIPLY", low, noise(nodes, links, co, 12.0, 3.0)))


def _timber(nodes, links, co):
    grain = _scaled(nodes, links, co, (8.0, 8.0, 80.0))
    n = noise(nodes, links, grain, 1.0, 5.0, 0.6)
    return ramp(nodes, links, n, [(0.3, 0x7a5636), (0.55, 0x9a7048), (0.75, 0xb88c5a)])


def _timber_x(nodes, links, co):
    grain = _scaled(nodes, links, co, (80.0, 8.0, 8.0))
    n = noise(nodes, links, grain, 1.0, 5.0, 0.6)
    return ramp(nodes, links, n, [(0.3, 0x7a5636), (0.55, 0x9a7048), (0.75, 0xb88c5a)])


def _timber_y(nodes, links, co):
    grain = _scaled(nodes, links, co, (8.0, 80.0, 8.0))
    n = noise(nodes, links, grain, 1.0, 5.0, 0.6)
    return ramp(nodes, links, n, [(0.3, 0x7a5636), (0.55, 0x9a7048), (0.75, 0xb88c5a)])


def _concrete(nodes, links, co):
    n = noise(nodes, links, co, 25.0, 6.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0xa89f8c), (0.55, 0xc4b99f), (0.8, 0xd6ccb4)])
    pits = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 180.0, 1.0), 0.72)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x7d7566)]), math_node(nodes, links, "MULTIPLY", pits, 0.5))


def _flat_noise(lo, hi, scale=20.0):
    def paint(nodes, links, co):
        return ramp(nodes, links, noise(nodes, links, co, scale, 4.0), [(0.3, lo), (0.7, hi)])
    return paint


# ---------------------------------------------------------------- dead tree (snag)

def snag():
    """A dead, bleached tree in unit space (about 0.9 wide, 0.9 tall): the
    game scales it to each tree's crown (wild_cover.zig)."""
    parts = []
    wood = kit.material("wood", _weathered_wood, 0.9)
    trunk = [(0, -0.05, 0), (0.014, 0.14, -0.009), (-0.015, 0.39, 0.008), (0.035, 0.65, 0.016)]
    radii = [0.086, 0.043, 0.035, 0.023]
    for k in range(3):
        a, b = trunk[k], trunk[k + 1]
        t = kit.tube(f"trunk{k}", wood, a, b, radii[k] if k else 0.07, radii[k + 1] * 1.05, sides=10, rings=4,
                     bend=lambda t, k=k: (0.006 * math.sin(t * 5 + k), 0, 0.005 * math.cos(t * 4 + k * 2)))
        kit.displace(t, 0.003, 0.02, levels=1)
        parts.append(t)
    # The broken, splintered top.
    top = kit.tube("top", wood, trunk[3], (-0.03, 0.8, -0.02), 0.024, 0.006, sides=7, rings=3,
                   bend=lambda t: (0.008 * math.sin(t * 6), 0, 0))
    parts.append(top)
    for i in range(3):
        a = i * 2.1 + 0.4
        parts.append(kit.tube(f"splinter{i}", wood, (0.035 + 0.008 * math.sin(a), 0.63, 0.016 + 0.008 * math.cos(a)),
                              (0.035 + 0.02 * math.sin(a), 0.7 + 0.02 * i, 0.016 + 0.02 * math.cos(a)), 0.006, 0.001, sides=4))
    # Root flare.
    for i in range(5):
        a = i * 2 * math.pi / 5 + 0.3
        r = kit.tube(f"root{i}", wood, (0.02 * math.sin(a), 0.06, 0.02 * math.cos(a)), (0.15 * math.sin(a), -0.03, 0.15 * math.cos(a)),
                     0.04, 0.012, sides=6, rings=3, bend=lambda t: (0, 0.02 * math.sin(t * math.pi), 0))
        parts.append(r)
    # Bare limbs: the same spiral as the code snag, with forks and kinks.
    c, d = trunk[2], trunk[3]
    for i in range(7):
        n = float(i)
        turn = n * 2.39996
        root = tuple(c[j] + (d[j] - c[j]) * n / 6 for j in range(3))
        span = 1 - 0.062 * n

        def loc(o, x, y, z, turn=turn):
            s, cc = math.sin(turn), math.cos(turn)
            return (o[0] + cc * x + s * z, o[1] + y, o[2] - s * x + cc * z)
        bend = loc(root, -0.027, 0.08, 0.16 * span)
        fork = loc(bend, 0.034, 0.12, 0.09 * span)
        tip = loc(fork, -0.042, 0.055, 0.085 * span)
        wob = lambda t, k=i: (0.006 * math.sin(t * 7 + k), 0.004 * math.sin(t * 5), 0)
        parts.append(kit.tube(f"limb{i}a", wood, root, bend, span * 0.024, span * 0.016, sides=6, rings=3, bend=wob))
        parts.append(kit.tube(f"limb{i}b", wood, bend, fork, span * 0.017, span * 0.009, sides=5, rings=2, bend=wob))
        parts.append(kit.tube(f"limb{i}c", wood, fork, tip, span * 0.010, 0.002, sides=4, rings=2))
        parts.append(kit.tube(f"limb{i}d", wood, fork, loc(fork, 0.05 * span, 0.04, 0.03), span * 0.007, 0.0015, sides=4))
        if i % 2 == 0:
            parts.append(kit.tube(f"limb{i}e", wood, bend, loc(bend, -0.12 * span, 0.068, 0.036), 0.011, 0.002, sides=5, rings=2))
    return parts


# ---------------------------------------------------------------- construction frame

def frame():
    """An open timber frame on a slab, in unit lot space (x, z from -0.5 to
    0.5, y 0 to 1): landmarks.zig scales it to the lot. The front (+z) stays
    open so the materials under the rafters show."""
    parts = []
    post_m = kit.material("post", _timber_y, 0.85)
    beam_x = kit.material("beamx", _timber_x, 0.85)
    beam_z = kit.material("beamz", _timber, 0.85)
    slab = kit.rounded_box("slab", kit.material("slab", _concrete, 0.95), (0, 0.04, 0), (0.97, 0.11, 0.97), radius=0.012, segments=2)
    kit.displace(slab, 0.002, 0.02, levels=1)
    parts.append(slab)
    # Formwork boards still nailed round the slab's edge.
    for k in (-1, 1):
        parts.append(kit.rounded_box(f"formx{k}", beam_x, (0, 0.07, k * 0.49), (0.99, 0.07, 0.012), radius=0.003, segments=1))
        parts.append(kit.rounded_box(f"formz{k}", beam_z, (k * 0.49, 0.07, 0), (0.012, 0.07, 0.99), radius=0.003, segments=1))
    for x in (-0.39, 0.39):
        for z in (-0.39, 0.39):
            parts.append(kit.rounded_box(f"post{x}{z}", post_m, (x, 0.51, z), (0.043, 0.98, 0.043), radius=0.006, segments=1))
        parts.append(kit.rounded_box(f"beamz{x}", beam_z, (x, 0.85, 0), (0.044, 0.08, 0.88), radius=0.006, segments=1))
        parts.append(kit.rounded_box(f"beamx{x}", beam_x, (0, 0.94, x), (0.86, 0.08, 0.05), radius=0.006, segments=1))
    # Middle posts at the back and sides, and joists across the top.
    parts.append(kit.rounded_box("postb", post_m, (0, 0.47, -0.39), (0.036, 0.9, 0.036), radius=0.005, segments=1))
    for x in (-0.39, 0.39):
        parts.append(kit.rounded_box(f"posts{x}", post_m, (x, 0.43, 0), (0.036, 0.82, 0.036), radius=0.005, segments=1))
    for z in (-0.13, 0.13):
        parts.append(kit.rounded_box(f"joist{z}", beam_x, (0, 0.92, z), (0.8, 0.045, 0.03), radius=0.004, segments=1))
    # Diagonal braces on the back and both sides.
    parts.append(kit.tube("braceb", post_m, (-0.37, 0.1, -0.395), (-0.02, 0.8, -0.395), 0.012, 0.012, sides=4))
    parts.append(kit.tube("braceb2", post_m, (0.37, 0.1, -0.395), (0.02, 0.8, -0.395), 0.012, 0.012, sides=4))
    for x in (-0.395, 0.395):
        parts.append(kit.tube(f"braces{x}", post_m, (x, 0.1, -0.37), (x, 0.76, -0.02), 0.012, 0.012, sides=4))
    # A scaffold plank along one side and a ladder leaning on a front post.
    parts.append(kit.rounded_box("plank", beam_z, (-0.33, 0.55, 0), (0.09, 0.015, 0.7), radius=0.003, segments=1))
    for x in (0.3, 0.36):
        parts.append(kit.tube(f"rail{x}", post_m, (x, 0.06, 0.47), (x, 0.9, 0.4), 0.008, 0.008, sides=4))
    for i in range(7):
        y = 0.14 + i * 0.11
        zz = 0.47 - 0.07 * (y - 0.06) / 0.84
        parts.append(kit.tube(f"rung{i}", post_m, (0.3, y, zz), (0.36, y, zz), 0.005, 0.005, sides=4, caps=False))
    # Materials under the rafters: a lumber stack and a tarp-covered pallet.
    for i in range(4):
        for j in range(3 - (i == 3)):
            parts.append(kit.rounded_box(f"lumber{i}{j}", beam_z, (-0.25 + j * 0.065, 0.13 + i * 0.045, -0.06 + 0.01 * ((i + j) % 2)),
                                         (0.06, 0.04, 0.46), radius=0.004, segments=1))
    parts.append(kit.rounded_box("pallet", beam_x, (0.21, 0.115, -0.06), (0.22, 0.04, 0.5), radius=0.004, segments=1))
    tarp = kit.blob("tarp", kit.material("tarp", _flat_noise(0x2f5f7a, 0x3f7593, 12.0), 0.7), (0.21, 0.19, -0.06), (0.2, 0.13, 0.5),
                    rough=0.06, subdiv=3, seed=5, squash=lambda g: 1.0 + 0.25 * max(0.0, -g.y))
    kit.displace(tarp, 0.004, 0.02)
    parts.append(tarp)
    # The striped barrier across the open front, on two A-frame legs.
    parts.append(kit.rounded_box("barrier", kit.material("barrier", _stripes((0x1e1c18, 0x2c2924), (0xd08a22, 0xe0a030), 22.0), 0.6),
                                 (0, 0.37, 0.43), (0.86, 0.1, 0.018), radius=0.004, segments=1))
    for x in (-0.36, 0.36):
        for dz in (-0.03, 0.03):
            parts.append(kit.tube(f"leg{x}{dz}", post_m, (x, 0.42, 0.43), (x, 0.08, 0.43 + dz * 1.6), 0.008, 0.008, sides=4))
    return parts


# ---------------------------------------------------------------- litter
# Each piece lies on the ground at y = 0 (litter.zig lifts it 1.5 cm) and is
# drawn with the piece's color as the instance tint, so the part that takes
# the color is painted near white. Paper and foil stay light so the tint
# reads as a printed wrapper rather than a dyed one.

def _printed(nodes, links, co):
    """Near-white print with a darker band and fine marks: the tint colors it."""
    n = noise(nodes, links, co, 40.0, 3.0)
    col = ramp(nodes, links, n, [(0.3, 0xe8e8e8), (0.7, 0xffffff)])
    band = axis(nodes, links, co, 0)
    band = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", band, 60.0))
    band = math_node(nodes, links, "GREATER_THAN", band, 0.55)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0xa8a8a8)]), math_node(nodes, links, "MULTIPLY", band, 0.6))


def _paper(nodes, links, co):
    return ramp(nodes, links, noise(nodes, links, co, 60.0, 4.0), [(0.3, 0xe2ddd2), (0.7, 0xfbf8f0)])


def _metal(nodes, links, co):
    return ramp(nodes, links, noise(nodes, links, co, 80.0, 3.0), [(0.3, 0xb4b4b0), (0.7, 0xdcdcd8)])


def litter_wrapper():
    m = kit.material("wrap", _printed, 0.4)
    body = kit.blob("body", m, (0, 0.012, 0), (0.22, 0.022, 0.14), rough=0.25, subdiv=3, seed=3, facets=4)
    kit.displace(body, 0.004, 0.01, levels=1)
    ends = []
    for k in (-1, 1):
        e = kit.blob(f"end{k}", m, (k * 0.125, 0.02, 0), (0.06, 0.03, 0.1), rough=0.35, subdiv=2, seed=k + 5, facets=3)
        kit.displace(e, 0.004, 0.008, levels=1)
        ends.append(e)
    return [body] + ends


def litter_napkin():
    m = kit.material("napkin", _paper, 0.9)
    ball = kit.blob("ball", m, (0, 0.045, 0), (0.15, 0.09, 0.13), rough=0.3, subdiv=3, seed=7, facets=6)
    kit.displace(ball, 0.006, 0.012, levels=1)
    flap = kit.sheet("flap", m, [(-0.04, 0.03, -0.02), (-0.09, 0.03, 0.03), (-0.12, 0.01, 0.08)], 0.08, thick=0.003)
    return [ball, flap]


def litter_cup():
    """A paper cup on its side with its lid half off and a straw."""
    m = kit.material("cup", _printed, 0.7)
    body = kit.tube("body", m, (-0.11, 0.044, 0), (0.11, 0.058, 0), 0.041, 0.055, sides=12, rings=3, caps=False)
    bottom = kit.tube("bottom", m, (-0.114, 0.044, 0), (-0.106, 0.044, 0), 0.042, 0.042, sides=12)
    rim = kit.tube("rim", kit.material("rim", _paper, 0.6), (0.108, 0.058, 0), (0.118, 0.058, 0), 0.058, 0.058, sides=12)
    straw = kit.tube("straw", kit.material("straw", _flat_noise(0xd04a38, 0xe05a42, 40.0), 0.5), (0.09, 0.06, 0.005), (0.19, 0.014, 0.02), 0.006, 0.006, sides=5)
    return [body, bottom, rim, straw]


def litter_can():
    m = kit.material("can", _printed, 0.35)
    metal = kit.material("metal", _metal, 0.3)
    body = kit.tube("body", m, (-0.08, 0.034, 0), (0.08, 0.034, 0), 0.033, 0.033, sides=12, rings=4, caps=False,
                    bend=lambda t: (0, -0.004 * math.sin(t * math.pi) if t > 0.4 else 0, 0))
    ends = [kit.tube("top", metal, (0.08, 0.034, 0), (0.092, 0.034, 0), 0.033, 0.028, sides=12),
            kit.tube("base", metal, (-0.092, 0.034, 0), (-0.08, 0.034, 0), 0.028, 0.033, sides=12)]
    return [body] + ends


def litter_bottle():
    m = kit.material("bottle", _printed, 0.25)
    cap = kit.material("cap", _flat_noise(0x3d6a8a, 0x4a7ea0, 30.0), 0.5)
    body = kit.tube("body", m, (-0.09, 0.036, 0), (0.07, 0.036, 0), 0.034, 0.034, sides=10, rings=4,
                    bend=lambda t: (0, 0, 0.002 * math.sin(t * 12)))
    neck = kit.tube("neck", m, (0.07, 0.036, 0), (0.13, 0.036, 0), 0.034, 0.014, sides=10, rings=2, caps=False)
    lid = kit.tube("lid", cap, (0.128, 0.036, 0), (0.15, 0.036, 0), 0.016, 0.016, sides=8)
    return [body, neck, lid]


def litter_box():
    """A small paper food box, flap open."""
    m = kit.material("box", _printed, 0.85)
    body = kit.rounded_box("body", m, (0, 0.045, 0), (0.18, 0.09, 0.16), radius=0.006, segments=1)
    kit.displace(body, 0.003, 0.03, levels=1)
    flap = kit.rounded_box("flap", m, (0, 0.11, 0.1), (0.17, 0.004, 0.08), radius=0.001, segments=1)
    flap.rotation_euler = (math.radians(-35), 0, 0)
    return [body, flap]


# ---------------------------------------------------------------- feeder lift

LIFT_S = 0.95  # half the cell's opening at the 2 m cell: feeder_lift.zig scales by half / 0.95
CAGE_S = 0.92  # half the cage
CAGE_H = 1.7
CAGE_DEPTH = CAGE_H + 0.45
GREEN = (0x5f6d4b, 0x72805c)  # lighter than the first 0x37412f: it read black in shade


def lift_hatch():
    """The fixed part round the release cell: dark shaft, striped rim, the
    rails the leaves run out on and the beacon's post."""
    s, rim = LIFT_S, 0.12
    parts = []
    parts.append(kit.rounded_box("pit", kit.material("pit", _flat_noise(0x0f0e0c, 0x1c1a16), 0.95), (0, 0.0, 0), (2 * s, 0.03, 2 * s), radius=0.004, segments=1))
    stripe = kit.material("rim", _stripes((0x1e1c18, 0x2b2822), (0xc8961e, 0xe0aa34), 16.0), 0.6)
    ink = kit.material("ink", _painted_steel((0x22211c, 0x2e2c26), 0.7), 0.6)
    for k in (-1, 1):
        parts.append(kit.rounded_box(f"rimz{k}", stripe, (0, 0.015, k * (s + rim * 0.5)), (2 * s, 0.07, rim), radius=0.012, segments=2))
        parts.append(kit.rounded_box(f"rimx{k}", stripe, (k * (s + rim * 0.5), 0.015, 0), (rim, 0.07, 2 * s), radius=0.012, segments=2))
        for j in (-1, 1):
            parts.append(kit.rounded_box(f"corner{k}{j}", ink, (k * (s + rim * 0.5), 0.018, j * (s + rim * 0.5)), (rim + 0.01, 0.076, rim + 0.01), radius=0.012, segments=2))
        rail = kit.material("rail", _painted_steel((0x45493f, 0x55594e), 0.55), 0.5)
        parts.append(kit.rounded_box(f"rail{k}", rail, (k * (s * 1.5 + rim), 0.005, 0), (s + 0.05, 0.03, 2 * s + 0.1), radius=0.006, segments=1))
        for j in (-1, 1):
            parts.append(kit.rounded_box(f"stop{k}{j}", ink, (k * (s * 2 + rim), 0.03, j * (s + 0.02)), (0.04, 0.05, 0.06), radius=0.008, segments=1))
    steel = kit.material("post", _painted_steel(GREEN), 0.6)
    b = -(s + rim + 0.18)
    parts.append(kit.tube("post", steel, (b, 0.0, b), (b, 0.68, b), 0.04, 0.035, sides=8))
    parts.append(kit.rounded_box("foot", steel, (b, 0.02, b), (0.16, 0.04, 0.16), radius=0.01, segments=1))
    parts.append(kit.rounded_box("housing", ink, (b, 0.7, b), (0.13, 0.05, 0.13), radius=0.01, segments=1))
    return parts


def lift_beacon():
    """The amber lamp on the post: drawn bright while the lift works."""
    lens = kit.blob("lens", kit.material("lens", _flat_noise(0xf0a030, 0xffc050, 30.0), 0.2), (0, 0.065, 0), (0.12, 0.13, 0.12), rough=0.0, subdiv=2, seed=1)
    cage = kit.material("guard", _painted_steel((0x22211c, 0x2e2c26), 0.75), 0.6)
    parts = [lens]
    for i in range(4):
        a = i * math.pi / 2 + math.pi / 4
        parts.append(kit.tube(f"guard{i}", cage, (0.068 * math.sin(a), 0.0, 0.068 * math.cos(a)), (0.0, 0.14, 0.0), 0.006, 0.006, sides=4,
                              bend=lambda t, a=a: (0.02 * math.sin(a) * math.sin(t * math.pi), 0, 0.02 * math.cos(a) * math.sin(t * math.pi))))
    return parts


def lift_leaf():
    """One sliding leaf of the hatch, centered (the other is the same turned
    half round): a tread plate with three raised strips and a grip slot."""
    s = LIFT_S
    plate = kit.material("plate", _treadplate, 0.45)
    parts = [kit.rounded_box("leaf", plate, (0, 0, 0), (s - 0.01, 0.045, 2 * s - 0.02), radius=0.01, segments=1)]
    strip = kit.material("strip", _painted_steel((0x3e423a, 0x4a4e45), 0.6), 0.6)
    for t in (-0.55, 0, 0.55):
        parts.append(kit.rounded_box(f"strip{t}", strip, (0, 0.025, t * s), (s * 0.8, 0.015, 0.08), radius=0.005, segments=1))
    for z in (-0.25, 0.25):
        parts.append(kit.tube(f"hinge{z}", strip, (s * 0.5 - 0.02, 0.012, z * s - 0.08), (s * 0.5 - 0.02, 0.012, z * s + 0.08), 0.018, 0.018, sides=6))
    return parts


def _treadplate(nodes, links, co):
    """Diamond tread: two crossing sine ridges over worn gray steel."""
    x = axis(nodes, links, co, 0)
    y = axis(nodes, links, co, 1)
    a = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "ADD", x, y), 70.0))
    b = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "SUBTRACT", x, y), 70.0))
    d = math_node(nodes, links, "GREATER_THAN", math_node(nodes, links, "MULTIPLY", a, b), 0.55)
    n = noise(nodes, links, co, 14.0, 4.0)
    col = ramp(nodes, links, n, [(0.3, 0x5d6058), (0.7, 0x72756b)])
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.3, 0x8a8c84), (0.7, 0x9fa198)]), math_node(nodes, links, "MULTIPLY", d, 0.8))
    dirt = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 6.0, 3.0), 0.6)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.3, 0x4a3f30), (0.7, 0x5e5140)]), math_node(nodes, links, "MULTIPLY", dirt, 0.5))


def lift_cage():
    """The rising cage without its walls: deck, under-frame, corner posts,
    roof grille and the long hydraulic ram (seen only while it is up)."""
    s, h = CAGE_S, CAGE_H
    post = s - 0.05
    steel = kit.material("steel", _painted_steel(GREEN), 0.55)
    bar = kit.material("bar", _painted_steel((0x767d70, 0x868d7f), 0.62), 0.5)
    deck = kit.material("deck", _treadplate, 0.6)
    parts = [kit.rounded_box("deck", deck, (0, -0.13, 0), (2 * s, 0.15, 2 * s), radius=0.02, segments=2),
             kit.rounded_box("under", steel, (0, -0.3, 0), (2 * s - 0.1, 0.2, 2 * s - 0.1), radius=0.02, segments=1)]
    for k in (-1, 1):
        for j in (-1, 1):
            parts.append(kit.tube(f"post{k}{j}", steel, (k * post, -0.25, j * post), (k * post, h, j * post), 0.055, 0.055, sides=8))
            parts.append(kit.rounded_box(f"cap{k}{j}", steel, (k * post, h + 0.03, j * post), (0.13, 0.03, 0.13), radius=0.01, segments=1))
    for k in (-1, 1):
        parts.append(kit.tube(f"roofx{k}", steel, (-post, h, k * post), (post, h, k * post), 0.045, 0.045, sides=6))
        parts.append(kit.tube(f"roofz{k}", steel, (k * post, h, -post), (k * post, h, post), 0.045, 0.045, sides=6))
    for i in range(1, 6):
        x = -post + 2 * post * i / 6
        parts.append(kit.tube(f"grille{i}", bar, (x, h, -post), (x, h, post), 0.02, 0.02, sides=5))
    ram = kit.material("ram", lambda n, l, c: ramp(n, l, noise(n, l, c, 40.0, 3.0), [(0.3, 0x8e9089), (0.7, 0xb0b2aa)]), 0.25)
    parts.append(kit.tube("ram", ram, (0, -0.4, 0), (0, -CAGE_DEPTH, 0), 0.12, 0.12, sides=12))
    parts.append(kit.tube("collar", steel, (0, -0.42, 0), (0, -0.55, 0), 0.16, 0.16, sides=12))
    return parts


def lift_wall():
    """One barred wall, hinged along x at the origin, standing up +y in the
    x-y plane. feeder_lift.zig turns it to each side and folds it out."""
    span = (CAGE_S - 0.05) - 0.09
    top = CAGE_H - 0.1
    steel = kit.material("steel", _painted_steel(GREEN), 0.55)
    bar = kit.material("bar", _painted_steel((0x767d70, 0x868d7f), 0.62), 0.5)
    parts = []
    for y, r in ((0.04, 0.035), (top, 0.035), (CAGE_H * 0.5, 0.028)):
        parts.append(kit.tube(f"rail{y}", steel, (-span, y, 0), (span, y, 0), r, r, sides=6))
    for x in (-span, span):
        parts.append(kit.tube(f"side{x}", steel, (x, 0.04, 0), (x, top, 0), 0.035, 0.035, sides=6))
    for b in range(1, 6):
        u = -span + 2 * span * b / 6
        parts.append(kit.tube(f"bar{b}", bar, (u, 0.04, 0), (u, top, 0), 0.018, 0.018, sides=5, caps=False))
    for x in (-span * 0.6, span * 0.6):
        parts.append(kit.tube(f"hinge{x}", steel, (x - 0.06, 0.0, 0), (x + 0.06, 0.0, 0), 0.03, 0.03, sides=6))
    return parts


PROPS.update({
    "dead_snag": {"build": snag, "tris": 700, "size": 512, "sharp": 70, "ray": 0.006, "ao": 0.45, "view": (0.9, 15)},
    "construction_frame": {"build": frame, "tris": 1400, "size": 512, "sharp": 50, "ray": 0.006, "ao": 0.5, "view": (0.9, 30)},
    "litter_wrapper": {"build": litter_wrapper, "tris": 90, "size": 128, "sharp": 60, "ray": 0.004, "ao": 0.3, "roughness": 0.45, "view": (0.8, 40)},
    "litter_napkin": {"build": litter_napkin, "tris": 90, "size": 128, "sharp": 60, "ray": 0.004, "ao": 0.4, "view": (0.8, 40)},
    "litter_cup": {"build": litter_cup, "tris": 130, "size": 128, "sharp": 60, "ray": 0.004, "ao": 0.35, "double": True, "view": (0.8, 40)},
    "litter_can": {"build": litter_can, "tris": 110, "size": 128, "sharp": 60, "ray": 0.004, "ao": 0.3, "roughness": 0.35, "view": (0.8, 40)},
    "litter_bottle": {"build": litter_bottle, "tris": 110, "size": 128, "sharp": 60, "ray": 0.004, "ao": 0.3, "roughness": 0.3, "view": (0.8, 40)},
    "litter_box": {"build": litter_box, "tris": 70, "size": 128, "sharp": 50, "ray": 0.004, "ao": 0.4, "view": (0.8, 40)},
    "lift_hatch": {"build": lift_hatch, "tris": 420, "size": 512, "sharp": 50, "ray": 0.008, "ao": 0.5, "view": (0.8, 40)},
    "lift_beacon": {"build": lift_beacon, "tris": 90, "size": 128, "sharp": 60, "ray": 0.004, "ao": 0.25, "ground": False, "roughness": 0.3, "view": (0.8, 25)},
    "lift_leaf": {"build": lift_leaf, "tris": 160, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.4, "view": (0.8, 40)},
    "lift_cage": {"build": lift_cage, "tris": 800, "size": 512, "sharp": 50, "ray": 0.01, "ao": 0.5, "ground": False, "view": (0.9, 20)},
    "lift_wall": {"build": lift_wall, "tris": 280, "size": 256, "sharp": 50, "ray": 0.008, "ao": 0.35, "ground": False, "view": (0.9, 20)},
})


# ---------------------------------------------------------------- tire

# vehicle_wheels.zig: a unit tire about X, inner face at -0.34, hubcap at
# +0.41, radius 1 (the hub matrix scales by the vehicle's tire radius).
TIRE_PROFILE = [(-0.30, 0.0), (-0.30, 0.66), (-0.345, 0.74), (-0.345, 0.84), (-0.325, 0.92), (-0.27, 0.975),
                (-0.16, 0.995), (0.0, 1.0), (0.16, 0.995), (0.27, 0.975), (0.325, 0.92), (0.35, 0.84),
                (0.355, 0.74), (0.335, 0.68)]
RIM_PROFILE = [(0.335, 0.68), (0.36, 0.66), (0.35, 0.62), (0.30, 0.58), (0.30, 0.50), (0.33, 0.46),
               (0.36, 0.25), (0.375, 0.21), (0.385, 0.19), (0.40, 0.14), (0.41, 0.09), (0.415, 0.0)]


def _rubber(nodes, links, co):
    """Black rubber, grayer with road dust toward the tread and low on the
    sidewall."""
    n = noise(nodes, links, co, 40.0, 4.0)
    rub = ramp(nodes, links, n, [(0.3, 0x262422), (0.7, 0x34312e)])
    r = radial_x(nodes, links, co)
    dust = math_node(nodes, links, "MULTIPLY", _ramp01(nodes, links, r, 0.8, 1.0), noise(nodes, links, co, 6.0, 3.0))
    return mix(nodes, links, rub, ramp(nodes, links, n, [(0.3, 0x5a5146), (0.7, 0x6b6153)]), math_node(nodes, links, "MULTIPLY", dust, 0.9))


def _ramp01(nodes, links, v, a, b):
    """0 at a, 1 at b, clamped."""
    return math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "SUBTRACT", v, a), 1.0 / (b - a), clamp=True)


def radial_x(nodes, links, co):
    """Distance from the game X axis (Blender X): the wheel's radius."""
    s = nodes.new("ShaderNodeSeparateXYZ")
    links.new(co, s.inputs[0])
    c = nodes.new("ShaderNodeCombineXYZ")
    links.new(s.outputs[1], c.inputs[1])
    links.new(s.outputs[2], c.inputs[2])
    ln = nodes.new("ShaderNodeVectorMath")
    ln.operation = "LENGTH"
    links.new(c.outputs[0], ln.inputs[0])
    return ln.outputs["Value"]


def _rim(nodes, links, co):
    """Cream painted steel wheel, road dirt toward the tire."""
    n = noise(nodes, links, co, 25.0, 4.0)
    paint = ramp(nodes, links, n, [(0.3, 0xc4b69a), (0.7, 0xd8ccb3)])
    r = radial_x(nodes, links, co)
    dirt = math_node(nodes, links, "MULTIPLY", _ramp01(nodes, links, r, 0.56, 0.68), noise(nodes, links, co, 12.0, 4.0))
    return mix(nodes, links, paint, ramp(nodes, links, n, [(0.3, 0x8a7d68), (0.7, 0x9c8f78)]), math_node(nodes, links, "MULTIPLY", dirt, 0.8, clamp=True))


# Fewer rings for the game mesh: the bake carries the small steps.
TIRE_GAME = [(-0.30, 0.0), (-0.30, 0.66), (-0.345, 0.80), (-0.31, 0.935), (-0.22, 0.965), (0.0, 0.965),
             (0.22, 0.965), (0.31, 0.935), (0.355, 0.80), (0.335, 0.68)]
RIM_GAME = [(0.335, 0.68), (0.36, 0.66), (0.30, 0.58), (0.30, 0.50), (0.36, 0.25), (0.385, 0.19), (0.41, 0.09), (0.415, 0.0)]
LUGS = 26


def _lugs(rubber, rounded):
    """Staggered, angled tread blocks standing 3.5 cm proud of the carcass,
    their tops at radius 1 (the radius the vehicle rides on)."""
    out = []
    for i in range(LUGS):
        for row, (x0, x1) in enumerate(((-0.30, -0.02), (0.02, 0.30))):
            a = 2 * math.pi * (i + 0.5 * row) / LUGS
            c = ((x0 + x1) / 2, 0.98 * math.cos(a), 0.98 * math.sin(a))
            size = (x1 - x0, 0.04, 0.13)
            if rounded:
                lug = kit.rounded_box(f"lug{i}_{row}", rubber, (0, 0, 0), size, radius=0.01, segments=1)
            else:
                lug = kit.rounded_box(f"lug{i}_{row}", rubber, (0, 0, 0), size, radius=0.0, segments=1)
            # Box x across the tread, Blender z out from the axle, y along the turn.
            lug.matrix_world = kit.Matrix.Translation(kit.G(*c)) @ kit.Matrix.Rotation(a, 4, "X") @ kit.Matrix.Rotation(0.2 * (1 if row else -1), 4, "Z")
            out.append(lug)
    return out


def _nuts(nut, sides):
    out = []
    for i in range(6):
        a = 2 * math.pi * i / 6
        out.append(kit.tube(f"nut{i}", nut, (0.355, 0.27 * math.cos(a), 0.27 * math.sin(a)), (0.39, 0.27 * math.cos(a), 0.27 * math.sin(a)), 0.026, 0.022, sides=sides))
    return out


def tire_game():
    rubber = kit.material("rubber", _rubber, 0.9)
    rim = kit.material("rim", _rim, 0.5)
    nut = kit.material("nut", _painted_steel((0x8f897c, 0xa49d8e), 0.7), 0.4)
    return ([kit.lathe("tire", rubber, TIRE_GAME, sides=28), kit.lathe("rim", rim, RIM_GAME, sides=28)]
            + _lugs(rubber, False) + _nuts(nut, 6))


def tire():
    """A chunky off-road tire on a cream steel wheel: staggered tread lugs,
    a sidewall bead, eight vent holes, six wheel nuts and a hubcap."""
    rubber = kit.material("rubber", _rubber, 0.9)
    rim = kit.material("rim", _rim, 0.5)
    dark = kit.material("hole", kit.flat(0x161514), 0.9)
    nut = kit.material("nut", _painted_steel((0x8f897c, 0xa49d8e), 0.7), 0.4)
    under = [(x, min(r, 0.965) if abs(x) < 0.3 else r) for x, r in TIRE_PROFILE]
    parts = [kit.lathe("carcass", rubber, under, sides=96), kit.lathe("wheel", rim, RIM_PROFILE, sides=96)]
    parts.append(kit.lathe("bead", rubber, [(0.352, 0.705), (0.362, 0.715), (0.362, 0.735), (0.352, 0.745)], sides=96))
    parts += _lugs(rubber, True)
    for i in range(8):
        a = 2 * math.pi * (i + 0.5) / 8
        parts.append(kit.tube(f"vent{i}", dark, (0.29, 0.54 * math.cos(a), 0.54 * math.sin(a)), (0.31, 0.54 * math.cos(a), 0.54 * math.sin(a)), 0.03, 0.03, sides=20))
    parts += _nuts(nut, 6)
    return parts


PROPS.update({
    "tire": {"build": tire, "game": tire_game, "tris": 1700, "size": 512, "sharp": 55, "ray": 0.05, "ao": 0.35, "ground": False, "view": (0.9, 15)},
})


# ---------------------------------------------------------------- rifle sights

# gear_model.zig draws camp/rifle_iron with its origin at sight-line
# coordinates (-0.0156, 0.0235, 0): the sights are modeled on the sight line
# (x 0, notch floor 28.5 mm and bead 34 mm above the bore) and shifted into
# the rifle model's own frame. They are merged into rifle_iron.glb.
RIFLE_ORIGIN = (-0.0156, 0.0235, 0.0)


def _blued(nodes, links, co):
    n = noise(nodes, links, co, 900.0, 3.0)
    return ramp(nodes, links, n, [(0.3, 0x1d1c20), (0.7, 0x2b2a2f)])


def _brass(nodes, links, co):
    n = noise(nodes, links, co, 900.0, 3.0)
    return ramp(nodes, links, n, [(0.3, 0xd9a84a), (0.7, 0xf0c66a)])


def rifle_sights():
    """Rear leaf with a U notch on a saddle, front blade on a ramp with a
    brass bead inside a round hood."""
    steel = kit.material("blued", _blued, 0.35)
    brass = kit.material("bead", _brass, 0.3)
    p = []
    # Rear: saddle clamped to the barrel, the leaf, the notch.
    p.append(kit.rounded_box("saddle", steel, (0, 0.0095, 0.667), (0.019, 0.009, 0.026), radius=0.002, segments=2))
    p.append(kit.rounded_box("screw", steel, (0, 0.0150, 0.6555), (0.006, 0.003, 0.004), radius=0.001, segments=1))
    for side in (-1, 1):
        p.append(kit.rounded_box(f"ear{side}", steel, (side * 0.0058, 0.02575, 0.6665), (0.0056, 0.0245, 0.003), radius=0.0008, segments=1))
    p.append(kit.rounded_box("leaf", steel, (0, 0.021, 0.6665), (0.0172, 0.015, 0.003), radius=0.0008, segments=1))
    # The U: a round floor at 28.5 mm, 6 mm wide.
    p.append(kit.tube("u", steel, (0, 0.0285 - 0.003, 0.665), (0, 0.0285 - 0.003, 0.668), 0.003, 0.003, sides=12))
    # Front: ramp, blade, bead, hood.
    p.append(kit.rounded_box("ramp", steel, (0, 0.0125, 1.082), (0.012, 0.01, 0.034), radius=0.0015, segments=1))
    p.append(kit.rounded_box("blade", steel, (0, 0.02575, 1.093), (0.0028, 0.0165, 0.004), radius=0.0005, segments=1))
    p.append(kit.blob("bead", brass, (0, 0.034, 1.0925), (0.005, 0.005, 0.005), rough=0.0, subdiv=2))
    hood = kit.tube("hood", steel, (0, 0.0295, 1.083), (0, 0.0295, 1.102), 0.0115, 0.0115, sides=16, caps=False)
    sol = hood.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = 0.0012
    p.append(hood)
    for ob in p:
        kit.settle(ob)
        ob.data.transform(kit.Matrix.Translation(kit.G(-RIFLE_ORIGIN[0], -RIFLE_ORIGIN[1], -RIFLE_ORIGIN[2])))
    return p


PROPS.update({
    "rifle_sights": {"build": rifle_sights, "tris": 420, "size": 128, "sharp": 50, "ray": 0.0015, "ao": 0.4, "ground": False,
                     "roughness": 0.4, "into": "rifle_iron", "view": (1.2, 20)},
})


# ---------------------------------------------------------------- cockpits

# cockpit.zig: the gauge faces lean back toward the seat. Right, up and the
# normal toward the driver, in game axes (+x is the driver's left).
DIAL_R = (-1.0, 0.0, 0.0)
DIAL_U = (0.0, 0.96, 0.28)
DIAL_N = (0.0, 0.28, -0.96)


def _framed(ob, origin, X, Y, Z):
    """Places a part built in a local game frame at origin with axes X, Y, Z
    (game vectors)."""
    A = kit.Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
    B = kit.Matrix(((X[0], Y[0], Z[0]), (X[1], Y[1], Z[1]), (X[2], Y[2], Z[2])))
    m = (A @ B @ A.inverted()).to_4x4()
    m.translation = kit.G(*origin)
    ob.matrix_world = m @ ob.matrix_world
    kit.settle(ob)
    return ob


def _box(name, mat, center, size, hi, radius=0.01):
    return kit.rounded_box(name, mat, center, size, radius=radius if hi else 0.0, segments=2 if hi else 1)


def _vinyl(base):
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 60.0, 5.0)
        grain = noise(nodes, links, co, 400.0, 2.0)
        col = ramp(nodes, links, n, [(0.3, base[0]), (0.7, base[1])])
        return mix(nodes, links, col, ramp(nodes, links, grain, [(0.0, base[0])]), math_node(nodes, links, "MULTIPLY", grain, 0.3))
    return paint


def _cloth(base):
    def paint(nodes, links, co):
        weave = noise(nodes, links, co, 700.0, 1.0)
        n = noise(nodes, links, co, 20.0, 3.0)
        col = ramp(nodes, links, n, [(0.3, base[0]), (0.7, base[1])])
        return mix(nodes, links, col, ramp(nodes, links, weave, [(0.0, base[0])]), math_node(nodes, links, "MULTIPLY", weave, 0.4))
    return paint


def _dial_parts(name, mats, face, radius, hi, ticks=11, inner=None):
    """A round instrument on the dash: housing, bezel, face and tick marks.
    face: the face's center (game). inner: the face radius (defaults to
    0.9 of the bezel)."""
    housing, bezel, dial, mark = mats
    sides = 28 if hi else 18
    inner = inner or radius * 0.9
    N = DIAL_N
    def along(k):
        return (face[0] + N[0] * k, face[1] + N[1] * k, face[2] + N[2] * k)
    out = [kit.tube(f"{name}_house", housing, along(-0.12), along(-0.004), radius * 0.85, radius * 1.05, sides=sides),
           kit.tube(f"{name}_bezel", bezel, along(-0.004), along(0.0), radius, radius * 0.96, sides=sides),
           kit.tube(f"{name}_face", dial, along(0.0), along(0.002), inner, inner * 0.99, sides=sides)]
    for i in range(ticks):
        f = i / (ticks - 1)
        a = (f - 0.5) * 4.2
        major = i % 5 == 0
        length = inner * (0.24 if major else 0.14)
        r0 = inner * 0.9 - length / 2
        d = [math.cos(a) * DIAL_U[k] + math.sin(a) * DIAL_R[k] for k in range(3)]
        side = [math.cos(a) * DIAL_R[k] - math.sin(a) * DIAL_U[k] for k in range(3)]
        c = along(0.0035)
        c = (c[0] + d[0] * r0, c[1] + d[1] * r0, c[2] + d[2] * r0)
        t = _box(f"{name}_tick{i}", mark, (0, 0, 0), (0.0045 if major else 0.003, length, 0.0015), False)
        out.append(_framed(t, c, side, d, N))
    return out


def gauge_needle():
    """A gauge's needle on its pivot: along +Y from the origin, +Z toward the
    driver (cockpit.zig turns it with the reading)."""
    return gauge_needle_game()


def gauge_needle_game():
    paint = kit.material("needle", kit.flat(0xe97c48), 0.4)
    cap = kit.material("cap", _painted_steel((0xb9ab8e, 0xcfc2a7), 0.8), 0.4)
    blade = kit.tube("blade", paint, (0, -0.012, 0.0022), (0, 0.058, 0.0022), 0.0028, 0.0009, sides=4)
    return [blade, kit.tube("pivot", cap, (0, 0, 0.0), (0, 0, 0.006), 0.009, 0.007, sides=10)]


def _torus(name, mat, R, r, sides, rings):
    """A ring in the local game x/y plane about the z axis (a steering rim)."""
    import bmesh
    bm = bmesh.new()
    loops = []
    for i in range(sides):
        a = 2 * math.pi * i / sides
        c = (R * math.cos(a), R * math.sin(a), 0.0)
        ring = []
        for j in range(rings):
            b = 2 * math.pi * j / rings
            p = (c[0] + r * math.cos(b) * math.cos(a), c[1] + r * math.cos(b) * math.sin(a), r * math.sin(b))
            ring.append(bm.verts.new(kit.G(*p)))
        loops.append(ring)
    for i in range(sides):
        a, b = loops[i], loops[(i + 1) % sides]
        for j in range(rings):
            bm.faces.new((a[j], a[(j + 1) % rings], b[(j + 1) % rings], b[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._object(name, bm, mat)


def _wheel_parts(hi):
    """The truck's steering wheel about its hub: rim radius 18 cm in the x/y
    plane, the column along +z (into the dash). Three spokes, left, right
    and down, as the wheel sits with the front tires straight."""
    grip = kit.material("grip", _vinyl((0x1f1e20, 0x2c2a2b)), 0.6)
    spoke = kit.material("spoke", _painted_steel((0x8b8676, 0xa39d8b), 0.75), 0.4)
    horn = kit.material("horn", _vinyl((0x232224, 0x2e2c2e)), 0.5)
    parts = [_torus("rim", grip, 0.183, 0.017 if hi else 0.016, 48 if hi else 20, 10 if hi else 6)]
    for i, a in enumerate((0.0, math.pi, -math.pi / 2)):
        tip = (0.172 * math.cos(a), 0.172 * math.sin(a), 0.0)
        parts.append(kit.tube(f"spoke{i}", spoke, (0.03 * math.cos(a), 0.03 * math.sin(a), 0.012), tip, 0.013, 0.009, sides=8 if hi else 5))
    parts.append(kit.tube("boss", horn, (0, 0, -0.012), (0, 0, 0.05), 0.05, 0.044, sides=24 if hi else 12))
    if hi:
        parts.append(kit.tube("emblem", spoke, (0, 0, -0.016), (0, 0, -0.012), 0.022, 0.022, sides=20))
    return parts


def cab_wheel():
    return _wheel_parts(True)


def cab_wheel_game():
    return _wheel_parts(False)


TRIM = (0x3f4d4d, 0x4b5958)  # between the two trucks' code colors 0x465849 and 0x435156


def _dash_parts(hi):
    """The utility trucks' dashboard about the dash point (0, sill, front
    pillar foot): the panel closing the opening behind the hood, a padded
    top, the speedometer and a fuel gauge before the driver, a radio and
    heater block in the middle, two vents, a glovebox, and the steering
    column down to the wheel's hub."""
    trim = kit.material("trim", _painted_steel(TRIM, 0.72), 0.55)
    pad = kit.material("pad", _vinyl((0x232325, 0x2f2f31)), 0.7)
    black = kit.material("black", _vinyl((0x161617, 0x1f1f21)), 0.5)
    bezel = kit.material("bezel", _painted_steel((0xb9ab8e, 0xcfc2a7), 0.8), 0.35)
    dial = kit.material("dial", kit.flat(0x262c2b), 0.6)
    mark = kit.material("mark", kit.flat(0xe7d8b4), 0.6)
    chrome = kit.material("chrome", _painted_steel((0x9a9a94, 0xb4b3ab), 0.85), 0.3)
    parts = [_box("panel", trim, (0, -0.091, -0.12), (1.59, 0.196, 0.38), hi, 0.02),
             _box("top", pad, (0, 0.005, -0.115), (1.59, 0.024, 0.41), hi, 0.01)]
    if hi:
        kit.displace(parts[1], 0.0015, 0.03, levels=1)
    # The instruments: speedometer (the needle is its own model) and a
    # small fuel gauge, both under one hood.
    speed = (0.34, 0.075, -0.168)  # cockpit.zig speedometer()
    parts += _dial_parts("speed", (black, bezel, dial, mark), speed, 0.087, hi, inner=0.079)
    fuel = (0.16, 0.052, -0.16)
    parts += _dial_parts("fuel", (black, bezel, dial, mark), fuel, 0.045, hi, ticks=5, inner=0.04)
    parts.append(_box("cowl", pad, (0.27, 0.082, -0.075), (0.36, 0.035, 0.17), hi, 0.012))
    # The face toward the seats is at z -0.31.
    face = -0.31
    parts.append(_box("radio", black, (0.0, -0.075, face - 0.01), (0.26, 0.07, 0.03), hi, 0.006))
    for i, x in enumerate((-0.09, 0.09)):
        parts.append(kit.tube(f"knob{i}", chrome, (x, -0.075, face - 0.025), (x, -0.075, face - 0.045), 0.014, 0.012, sides=12 if hi else 8))
    parts.append(_box("dial_win", bezel, (0.0, -0.06, face - 0.027), (0.11, 0.022, 0.004), hi, 0.002))
    parts.append(_box("heater", black, (0.0, -0.15, face - 0.008), (0.24, 0.05, 0.02), hi, 0.005))
    for i, x in enumerate((-0.06, 0.0, 0.06)):
        parts.append(_box(f"slider{i}", chrome, (x, -0.15, face - 0.02), (0.012, 0.022, 0.008), hi, 0.002))
    for i, x in enumerate((-0.56, 0.62)):
        parts.append(_box(f"vent{i}", black, (x, -0.04, face - 0.008), (0.14, 0.06, 0.02), hi, 0.006))
        if hi:
            for j in range(4):
                parts.append(_box(f"vane{i}{j}", trim, (x, -0.058 + j * 0.012, face - 0.02), (0.13, 0.004, 0.006), hi, 0.001))
    parts.append(_box("glovebox", trim, (-0.42, -0.10, face - 0.006), (0.36, 0.12, 0.014), hi, 0.008))
    parts.append(_box("latch", chrome, (-0.42, -0.055, face - 0.016), (0.05, 0.014, 0.008), hi, 0.002))
    parts.append(kit.tube("key", chrome, (0.18, -0.13, face), (0.18, -0.13, face - 0.03), 0.012, 0.01, sides=10 if hi else 6))
    # The steering column from the dash down to the wheel's hub.
    hub = (0.34, -0.048, -0.34)
    parts.append(kit.tube("column", black, (hub[0], hub[1] - 0.035, hub[2] + 0.09), (0.34, -0.13, -0.29), 0.045, 0.05, sides=16 if hi else 10))
    parts.append(kit.tube("shroud", black, (0.34, -0.11, -0.30), (0.34, -0.15, -0.20), 0.065, 0.07, sides=16 if hi else 10))
    parts.append(kit.tube("stalk", black, (0.28, -0.085, -0.255), (0.17, -0.09, -0.27), 0.007, 0.006, sides=6 if hi else 4))
    return parts


def cab_dash():
    return _dash_parts(True)


def cab_dash_game():
    return _dash_parts(False)


HELI_TRIM = (0x2f413c, 0x3a4c46)
FLIGHT_DIAL = (0.0, 1.398, 2.175)


def _heli_parts(hi):
    """The helicopter's inner shell in the aircraft's frame (cockpit.zig
    flight): brow, sills, bulkhead, floor, the frame round the side panes,
    two seats, the instrument panel with three dials (the attitude face and
    the needles are drawn on top) and a row of switches."""
    trim = kit.material("trim", _painted_steel(HELI_TRIM, 0.75), 0.55)
    seal = kit.material("seal", _vinyl((0x1f2524, 0x2a3130)), 0.7)
    brass = kit.material("brass", _brass, 0.3)
    cloth = kit.material("cloth", _cloth((0x5a4a36, 0x6c5a43)), 0.9)
    black = kit.material("black", _vinyl((0x161617, 0x1f1f21)), 0.5)
    bezel = kit.material("bezel", _painted_steel((0xa9a892, 0xc0bfa8), 0.8), 0.35)
    dial = kit.material("dial", kit.flat(0x262c2b), 0.6)
    mark = kit.material("mark", kit.flat(0xe7d8b4), 0.6)
    face = kit.material("face", _vinyl((0x2b3232, 0x363d3d)), 0.6)
    floor = kit.material("floor", _treadplate if hi else kit.flat(0x3a3d3a), 0.7)
    parts = [_box("brow", trim, (0, 2.203, 1.06), (1.78, 0.10, 1.72), hi, 0.03),
             _box("strip", seal, (0, 2.148, 1.895), (1.60, 0.034, 0.105), hi, 0.01),
             _box("bulkhead", trim, (0, 1.39, 0.238), (1.78, 1.57, 0.08), hi, 0.02),
             _box("floor", floor, (0, 0.62, 1.23), (1.74, 0.16, 2.04), hi, 0.02)]
    n = 9 if hi else 6
    for sign in (-1, 1):
        post = (sign * 0.70, 1.035, 2.197)
        brow = (sign * 0.73, 2.16, 1.91)
        rear = (sign * 0.85, 1.045, 0.43)
        ridge = (sign * 0.863, 2.16, 0.43)
        parts.append(kit.tube(f"post{sign}", trim, post, brow, 0.048, 0.037, sides=n))
        parts.append(kit.tube(f"postseal{sign}", seal, (post[0], post[1], post[2] - 0.027), (brow[0], brow[1], brow[2] - 0.027), 0.032, 0.028, sides=n - 2))
        parts.append(kit.tube(f"browrail{sign}", trim, brow, ridge, 0.044, 0.058, sides=n))
        parts.append(kit.tube(f"rearpost{sign}", seal, rear, ridge, 0.061, 0.062, sides=n))
        parts.append(kit.tube(f"sillrail{sign}", trim, rear, post, 0.052, 0.049, sides=n))
        parts.append(_box(f"sill{sign}", trim, (sign * 0.841, 0.838, 1.22), (0.10, 0.47, 1.91), hi, 0.02))
        parts.append(_box(f"brassstrip{sign}", brass, (sign * 0.781, 0.955, 1.23), (0.03, 0.028, 0.25), hi, 0.006))
        # Seats: a frame, a cushion and a back cushion with a seam.
        parts.append(_box(f"seatbase{sign}", seal, (sign * 0.52, 0.76, 1.01), (0.42, 0.2, 0.73), hi, 0.02))
        parts.append(_box(f"cushion{sign}", cloth, (sign * 0.52, 0.915, 1.03), (0.40, 0.11, 0.66), hi, 0.045))
        parts.append(_box(f"back{sign}", seal, (sign * 0.52, 1.276, 0.683), (0.42, 0.82, 0.134), hi, 0.03))
        parts.append(_box(f"backpad{sign}", cloth, (sign * 0.52, 1.30, 0.755), (0.38, 0.66, 0.05), hi, 0.022))
        if hi:
            kit.displace(parts[-1], 0.004, 0.08, levels=1)
            kit.displace(parts[-3], 0.004, 0.08, levels=1)
            parts.append(_box(f"belt{sign}", black, (sign * 0.42, 1.30, 0.785), (0.05, 0.62, 0.006), hi, 0.003))
            parts.append(_box(f"seam{sign}", seal, (sign * 0.52, 1.30, 0.782), (0.36, 0.006, 0.004), hi, 0.002))
    # The panel and its hood.
    parts += [_box("panel", trim, (0, 1.198, 2.339), (0.87, 0.625, 0.214), hi, 0.02),
              _box("lip", seal, (0, 1.514, 2.318), (0.91, 0.030, 0.238), hi, 0.012),
              _box("face", face, (0, 1.258, 2.227), (0.84, 0.417, 0.02), hi, 0.006),
              _box("brassline", brass, (0, 1.251, 2.213), (0.81, 0.009, 0.015), hi, 0.003)]
    for x in (0.225, -0.225):
        parts += _dial_parts(f"g{x}", (black, bezel, dial, mark), (FLIGHT_DIAL[0] + x, FLIGHT_DIAL[1], FLIGHT_DIAL[2]), 0.087, hi, inner=0.079)
    # The attitude dial's housing and bezel only: the sky and earth face is
    # drawn by cockpit.attitude over the dark bowl.
    N = DIAL_N
    def at(k):
        return (FLIGHT_DIAL[0] + N[0] * k, FLIGHT_DIAL[1] + N[1] * k, FLIGHT_DIAL[2] + N[2] * k)
    parts.append(kit.tube("att_house", black, at(-0.10), at(-0.007), 0.082, 0.103, sides=28 if hi else 18))
    parts.append(kit.tube("att_bezel", bezel, at(-0.007), at(0.0), 0.102, 0.096, sides=28 if hi else 18))
    parts.append(kit.tube("att_bowl", dial, at(0.0003), at(0.0012), 0.092, 0.092, sides=28 if hi else 18))
    for i in range(6):
        x = i * 0.124 - 0.31
        parts.append(kit.tube(f"boss{i}", seal, (x, 1.189, 2.218), (x, 1.189, 2.194), 0.028, 0.023, sides=10 if hi else 6))
        tip = (x, 1.209, 2.163)
        parts.append(kit.tube(f"toggle{i}", bezel, (x, 1.189, 2.193), tip, 0.006, 0.005, sides=6 if hi else 4))
        knob = kit.material(f"knob{i}", kit.flat(0xba4c2b if i == 0 else 0xb8bda3), 0.5)
        parts.append(kit.tube(f"knob{i}", knob, tip, (tip[0], tip[1] + 0.006, tip[2] - 0.01), 0.011, 0.01, sides=8 if hi else 5))
    if hi:
        # Labels under the switches and screws in the panel's corners.
        for i in range(6):
            x = i * 0.124 - 0.31
            parts.append(_box(f"label{i}", mark, (x, 1.150, 2.217), (0.05, 0.008, 0.002), hi, 0.001))
        for sx in (-0.4, 0.4):
            for sy in (1.07, 1.45):
                parts.append(kit.tube(f"screw{sx}{sy}", bezel, (sx, sy, 2.218), (sx, sy, 2.214), 0.007, 0.007, sides=8))
    return parts


def heli_cockpit():
    return _heli_parts(True)


def heli_cockpit_game():
    return _heli_parts(False)


PROPS.update({
    "gauge_needle": {"build": gauge_needle, "game": gauge_needle_game, "tris": 60, "size": 128, "sharp": 50, "ray": 0.004, "ao": 0.2, "ground": False, "roughness": 0.4, "view": (1.0, 30)},
    "cab_wheel": {"build": cab_wheel, "game": cab_wheel_game, "tris": 600, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.3, "ground": False, "roughness": 0.55, "view": (0.9, 30)},
    "cab_dash": {"build": cab_dash, "game": cab_dash_game, "tris": 1400, "size": 512, "sharp": 45, "ray": 0.008, "ao": 0.45, "ground": False, "view": (0.6, 25)},
    "heli_cockpit": {"build": heli_cockpit, "game": heli_cockpit_game, "tris": 2600, "size": 512, "sharp": 45, "ray": 0.01, "ao": 0.45, "ground": False, "view": (0.5, 20)},
})


# ---------------------------------------------------------------- batch 4: room contents

def _fossil(nodes, links, co):
    """Fossil bone: tan mineral with darker mottling and fine cracks."""
    n = noise(nodes, links, co, 22.0, 6.0, 0.62)
    col = ramp(nodes, links, n, [(0.3, 0x8a6f4c), (0.5, 0xb0946a), (0.7, 0xcdb68c)])
    crack = math_node(nodes, links, "LESS_THAN", noise(nodes, links, co, 70.0, 3.0, 0.5, 1.5), 0.32)
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x4a3825)]), math_node(nodes, links, "MULTIPLY", crack, 0.7))
    stain = noise(nodes, links, co, 9.0, 3.0)
    return mix(nodes, links, col, ramp(nodes, links, stain, [(0.3, 0x6a4e32), (0.7, 0x7c5c3a)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", stain, 0.62), 0.5))


def _matrix(nodes, links, co):
    """The rock and sand the bone is still set in."""
    n = noise(nodes, links, co, 40.0, 6.0, 0.65)
    col = ramp(nodes, links, n, [(0.3, 0x9a8a6c), (0.55, 0xb8a684), (0.8, 0xcfc09c)])
    grit = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 260.0, 1.0), 0.66)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x6f6450)]), math_node(nodes, links, "MULTIPLY", grit, 0.6))


def _tray_wood(nodes, links, co):
    grain = _scaled(nodes, links, co, (8.0, 60.0, 8.0))
    n = noise(nodes, links, grain, 1.0, 5.0, 0.6)
    return ramp(nodes, links, n, [(0.3, 0x6e5234), (0.55, 0x8c6a45), (0.75, 0xa07c52)])


def _label(nodes, links, co):
    lines = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", axis(nodes, links, co, 0), 900.0))
    ink = math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", lines, 0.7),
                    math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 300.0, 2.0), 0.45))
    return mix(nodes, links, ramp(nodes, links, noise(nodes, links, co, 30.0), [(0.3, 0xe6dcc0), (0.7, 0xf2ead2)]), ramp(nodes, links, lines, [(0.0, 0x34383f)]), ink)


def _tray(parts, wood, sand):
    """The shallow tray of the lab shelves (room_displays.zig): 0.36 by 0.8
    on the shelf at the origin, rims to 7 cm, a bed of matrix inside."""
    parts.append(kit.rounded_box("base", wood, (0, 0.016, 0), (0.36, 0.012, 0.8), radius=0.003, segments=1))
    for k in (-1, 1):
        parts.append(kit.rounded_box(f"rimx{k}", wood, (0, 0.042, k * 0.392), (0.36, 0.056, 0.016), radius=0.003, segments=1))
        parts.append(kit.rounded_box(f"rimz{k}", wood, (k * 0.172, 0.042, 0), (0.016, 0.056, 0.77), radius=0.003, segments=1))
    bed = kit.rounded_box("bed", sand, (0, 0.04, 0), (0.33, 0.035, 0.77), radius=0.01, segments=2)
    kit.displace(bed, 0.005, 0.04)
    parts.append(bed)
    parts.append(kit.rounded_box("tag", kit.material("tag", _label, 0.8), (0.12, 0.058, 0.4), (0.07, 0.03, 0.004), radius=0.001, segments=1))


def fossil_tray_a():
    """A femur half freed from its matrix, as the code bone lay: along z,
    the knuckle at the back."""
    parts = []
    wood = kit.material("wood", _tray_wood, 0.8)
    sand = kit.material("matrix", _matrix, 0.95)
    _tray(parts, wood, sand)
    bone = kit.material("bone", _fossil, 0.7)
    shaft = kit.tube("shaft", bone, (0, 0.085, -0.22), (0.04, 0.085, 0.18), 0.045, 0.036, sides=10, rings=6,
                     bend=lambda t: (0.012 * math.sin(t * math.pi), 0.006 * math.sin(t * 6), 0))
    kit.displace(shaft, 0.004, 0.02, levels=1)
    parts.append(shaft)
    for i, (c, s) in enumerate((((-0.025, 0.09, -0.25), (0.09, 0.09, 0.1)), ((0.03, 0.088, -0.27), (0.075, 0.08, 0.085)),
                                 ((0.047, 0.084, 0.21), (0.11, 0.075, 0.075)), ((0.06, 0.1, 0.19), (0.05, 0.05, 0.05)))):
        k = kit.blob(f"knuckle{i}", bone, c, s, rough=0.08, subdiv=2, seed=i)
        kit.displace(k, 0.004, 0.02, levels=1)
        parts.append(k)
    # Loose fragments and a brush.
    for i in range(4):
        parts.append(kit.blob(f"chip{i}", bone, (-0.11 + 0.03 * i, 0.062, 0.25 - 0.09 * i), (0.03, 0.018, 0.025), rough=0.2, subdiv=1, seed=10 + i, facets=3))
    parts.append(kit.tube("brush", wood, (-0.12, 0.066, -0.32), (-0.08, 0.066, -0.12), 0.007, 0.007, sides=6))
    parts.append(kit.rounded_box("bristle", kit.material("bristle", _flat_noise(0x2a2420, 0x3c342c, 60.0), 0.9), (-0.125, 0.066, -0.345), (0.02, 0.012, 0.04), radius=0.004, segments=1))
    return parts


def fossil_tray_b():
    """Three vertebrae in a row and a rib, for the trays between femurs."""
    parts = []
    wood = kit.material("wood", _tray_wood, 0.8)
    sand = kit.material("matrix", _matrix, 0.95)
    _tray(parts, wood, sand)
    bone = kit.material("bone", _fossil, 0.7)
    for i in range(3):
        z = -0.2 + 0.15 * i
        body = kit.tube(f"centrum{i}", bone, (0, 0.08, z - 0.05), (0, 0.08, z + 0.05), 0.045, 0.043, sides=10, rings=2,
                        bend=lambda t: (0, 0.008 * math.sin(t * math.pi), 0))
        kit.displace(body, 0.003, 0.02, levels=1)
        parts.append(body)
        parts.append(kit.tube(f"spine{i}", bone, (0, 0.12, z), (0.005, 0.2, z - 0.035), 0.022, 0.008, sides=6))
        for s in (-1, 1):
            parts.append(kit.tube(f"wing{i}{s}", bone, (0, 0.11, z), (s * 0.09, 0.118, z - 0.01), 0.014, 0.008, sides=5))
    rib = kit.tube("rib", bone, (0.1, 0.064, -0.3), (0.06, 0.064, 0.34), 0.016, 0.008, sides=7, rings=8,
                   bend=lambda t: (0.06 * math.sin(t * math.pi), 0.004, 0))
    parts.append(rib)
    return parts


def _shell(nodes, links, co):
    """Cream eggshell with small brown speckles, denser toward the top."""
    base = ramp(nodes, links, noise(nodes, links, co, 14.0, 3.0), [(0.3, 0xddd3ae), (0.7, 0xece4c4)])
    spots = noise(nodes, links, co, 38.0, 1.0)
    up = math_node(nodes, links, "MULTIPLY_ADD", axis(nodes, links, co, 2), 1.6, -1.2, clamp=True)
    cut = math_node(nodes, links, "SUBTRACT", 0.7, math_node(nodes, links, "MULTIPLY", up, 0.08))
    speck = math_node(nodes, links, "GREATER_THAN", spots, cut)
    return mix(nodes, links, base, ramp(nodes, links, spots, [(0.5, 0x7a5a3a), (0.8, 0x5a4028)]), math_node(nodes, links, "MULTIPLY", speck, 0.85))


def incubator_egg():
    """One egg in an incubator cradle (room_displays.zig: centered 1.17 m up,
    34 cm wide, 46 cm tall). The heat lamp above stays code."""
    egg = kit.blob("egg", kit.material("shell", _shell, 0.45), (0, 1.17, 0), (0.34, 0.46, 0.34), rough=0.0, subdiv=4,
                   squash=lambda g: 1.0 - 0.09 * g.y - 0.03 * g.y * g.y)
    kit.settle(egg)
    kit.displace(egg, 0.0015, 0.02, levels=1)
    return [egg]


def _hide(olive, cream):
    """Olive hide with dark blotches on the back and a cream underside."""
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 30.0, 5.0)
        col = ramp(nodes, links, n, [(0.3, olive[0]), (0.7, olive[1])])
        blotch = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 16.0, 3.0), 0.6)
        col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x3f3f26)]), math_node(nodes, links, "MULTIPLY", blotch, 0.55))
        belly = math_node(nodes, links, "MULTIPLY_ADD", axis(nodes, links, co, 2), -22.0, 3.1, clamp=True)
        scales = noise(nodes, links, co, 400.0, 2.0)
        col = mix(nodes, links, col, ramp(nodes, links, scales, [(0.3, cream[0]), (0.7, cream[1])]), belly)
        return mix(nodes, links, col, ramp(nodes, links, scales, [(0.0, 0x2e2d1c)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", scales, 0.66), 0.25))
    return paint


def hatchling():
    """A young sauropod for the nursery pen, about 66 cm nose to tail,
    facing +z (room_displays.zig hatchling)."""
    skin = kit.material("skin", _hide((0x5f5e38, 0x767446), (0xa89d78, 0xbcb18c)), 0.65)
    eye = kit.material("eye", _flat_noise(0x17120e, 0x2b231d, 80.0), 0.15)
    parts = []
    body = kit.blob("body", skin, (0, 0.16, -0.01), (0.25, 0.22, 0.34), rough=0.03, subdiv=3, seed=1,
                    squash=lambda g: 1.0 + 0.08 * g.y - 0.05 * max(0.0, -g.y))
    parts.append(body)
    neck = kit.tube("neck", skin, (0, 0.2, 0.1), (0, 0.38, 0.2), 0.068, 0.04, sides=10, rings=5,
                    bend=lambda t: (0, 0, -0.02 * math.sin(t * math.pi)))
    parts.append(neck)
    head = kit.blob("head", skin, (0, 0.395, 0.235), (0.1, 0.09, 0.15), rough=0.02, subdiv=3, seed=2,
                    squash=lambda g: 1.0 - 0.18 * max(0.0, g.z) * max(0.0, -g.y))
    parts.append(head)
    tail = kit.tube("tail", skin, (0, 0.17, -0.14), (0, 0.06, -0.42), 0.075, 0.008, sides=10, rings=8,
                    bend=lambda t: (0.04 * math.sin(t * 2.6), 0.03 * math.sin(t * math.pi), 0))
    parts.append(tail)
    for side in (-1, 1):
        for z, r in ((0.09, 0.042), (-0.09, 0.048)):
            hip = (side * 0.085, 0.15, z)
            foot = (side * 0.095, 0.02, z + 0.01)
            parts.append(kit.tube(f"leg{side}{z}", skin, hip, foot, r, r * 0.9, sides=8, rings=3,
                                  bend=lambda t: (0, 0, 0.012 * math.sin(t * math.pi))))
            parts.append(kit.blob(f"foot{side}{z}", skin, (side * 0.095, 0.014, z + 0.025), (r * 2.1, 0.03, r * 2.4), rough=0.02, subdiv=2, seed=3))
        parts.append(kit.blob(f"eye{side}", eye, (side * 0.042, 0.41, 0.25), (0.024, 0.024, 0.024), rough=0.0, subdiv=2))
        parts.append(kit.blob(f"nostril{side}", eye, (side * 0.015, 0.405, 0.305), (0.008, 0.005, 0.008), rough=0.0, subdiv=1))
    for p in parts:
        kit.settle(p)
    for p in (body, neck, head, tail):
        kit.displace(p, 0.0025, 0.012, levels=1)
    return parts


def _leather_cover(nodes, links, co):
    n = noise(nodes, links, co, 60.0, 6.0)
    col = ramp(nodes, links, n, [(0.3, 0x3e2213), (0.6, 0x55301b), (0.8, 0x6a3e24)])
    scuff = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 25.0, 4.0), 0.66)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x7a5a40)]), math_node(nodes, links, "MULTIPLY", scuff, 0.4))


def _written(nodes, links, co):
    """Cream pages ruled with lines of faded handwriting."""
    paper = ramp(nodes, links, noise(nodes, links, co, 20.0, 3.0), [(0.3, 0xe4dcc4), (0.7, 0xf1ead6)])
    rows = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", axis(nodes, links, co, 1), 260.0))
    row = math_node(nodes, links, "GREATER_THAN", rows, 0.8)
    words = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, _scaled(nodes, links, co, (160.0, 40.0, 40.0)), 1.0, 3.0), 0.5)
    ink = math_node(nodes, links, "MULTIPLY", row, words)
    return mix(nodes, links, paper, ramp(nodes, links, rows, [(0.0, 0x4a4e62)]), math_node(nodes, links, "MULTIPLY", ink, 0.5))


def journal():
    """The owner's journal lying open on the desk, spine along z (room
    displays: 24 by 32 cm). Modeled 4 cm thick; the game scales its height
    with the pages written."""
    cover = kit.material("cover", _leather_cover, 0.6)
    page = kit.material("page", _written, 0.9)
    edge = kit.material("edge", _flat_noise(0xcfc4a6, 0xddd3b8, 300.0), 0.9)
    parts = [kit.rounded_box("board", cover, (0, 0.003, 0), (0.25, 0.006, 0.325), radius=0.002, segments=1)]
    for side in (-1, 1):
        x = side * 0.059
        # A page block that curls up toward the spine.
        block = kit.rounded_box(f"block{side}", edge, (x, 0.017, 0), (0.112, 0.022, 0.3), radius=0.004, segments=1)
        parts.append(block)
        top = kit.rounded_box(f"page{side}", page, (x, 0.03, 0), (0.11, 0.004, 0.298), radius=0.001, segments=1, sag=0.0)
        for v in top.data.vertices:
            gx = v.co.x + x
            v.co.z += 0.007 * max(0.0, 1 - abs(gx) / 0.03) - 0.003 * (abs(gx) / 0.12)
        parts.append(top)
    parts.append(kit.rounded_box("spine", cover, (0, 0.012, 0), (0.016, 0.02, 0.325), radius=0.004, segments=1))
    ribbon = kit.material("ribbon", _flat_noise(0x7d1714, 0x9e231c, 60.0), 0.6)
    parts.append(kit.rounded_box("ribbon", ribbon, (0.02, 0.035, 0.02), (0.006, 0.002, 0.3), radius=0.0, segments=1))
    parts.append(kit.rounded_box("tail", ribbon, (0.024, 0.008, 0.178), (0.006, 0.014, 0.04), radius=0.0, segments=1))
    for p in parts:
        kit.settle(p)
    return parts


TOOTH_LEANS = (0.35, 0.51, 0.67, 0.83, 0.99)


def _enamel(nodes, links, co):
    """Old enamel: ivory with fine streaks along the tooth, a stained root."""
    n = noise(nodes, links, _scaled(nodes, links, co, (12.0, 12.0, 40.0)), 1.0, 5.0)
    col = ramp(nodes, links, n, [(0.3, 0xcfc4a2), (0.55, 0xe3d9bb), (0.8, 0xf0e8cf)])
    root = math_node(nodes, links, "MULTIPLY_ADD", axis(nodes, links, co, 2), -5.0, 1.15, clamp=True)
    dirt = ramp(nodes, links, noise(nodes, links, co, 18.0, 4.0), [(0.3, 0x5c4630), (0.7, 0x7d6244)])
    col = mix(nodes, links, col, dirt, root)
    chip = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 50.0, 3.0), 0.7)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x9a8a68)]), math_node(nodes, links, "MULTIPLY", chip, 0.4))


def tooth():
    """The giant's curved tooth at the story clue's size (walk.zig clues:
    five 30 cm lengths from a 20 cm root, leaning further toward +z each
    length). Cross-section is a blade: narrower across x, with keeled front
    and back edges."""
    pts = [(0.0, 0.0, 0.0)]
    for lean in TOOTH_LEANS:
        x, y, z = pts[-1]
        pts.append((0.0, y + 0.3 * math.cos(lean), z + 0.3 * math.sin(lean)))
    # Smooth the joints: sample a Catmull-Rom path, 4 steps a length.
    def at(t):
        i = min(int(t), len(pts) - 2)
        u = t - i
        p0, p1, p2 = pts[max(i - 1, 0)], pts[i], pts[i + 1]
        p3 = pts[min(i + 2, len(pts) - 1)]
        return tuple(0.5 * ((2 * p1[k]) + (-p0[k] + p2[k]) * u + (2 * p0[k] - 5 * p1[k] + 4 * p2[k] - p3[k]) * u * u
                            + (-p0[k] + 3 * p1[k] - 3 * p2[k] + p3[k]) * u * u * u) for k in range(3))
    steps = 20
    bm = kit.bmesh.new()
    rings = []
    sides = 12
    for s in range(steps + 1):
        t = 5.0 * s / steps
        c = kit.G(*at(t))
        d = kit.G(*at(min(t + 0.05, 5.0))) - kit.G(*at(max(t - 0.05, 0.0)))
        d.normalize()
        side = kit.Vector((1, 0, 0))
        nrm = d.cross(side).normalized()
        r = 0.2 * (0.78 ** t) * (1 - (t / 5.0) ** 3 * 0.85)
        if s == steps:
            rings.append([bm.verts.new(c + d * 0.01)])
            continue
        ring = []
        for k in range(sides):
            a = 2 * math.pi * k / sides
            ca, sa = math.cos(a), math.sin(a)
            # A blade: 0.72 as wide across x, pinched to a keel front and back.
            keel = 1.0 + 0.08 * (abs(ca) ** 6)
            ring.append(bm.verts.new(c + side * (sa * r * 0.72) + nrm * (ca * r * keel)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for k in range(sides):
            if len(b) == 1:
                bm.faces.new((a[k], a[(k + 1) % sides], b[0]))
            else:
                bm.faces.new((a[k], a[(k + 1) % sides], b[(k + 1) % sides], b[k]))
    bm.faces.new(list(reversed(rings[0])))
    kit.bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    ob = kit._object("tooth", bm, kit.material("enamel", _enamel, 0.4))
    kit.displace(ob, 0.004, 0.06, levels=1)
    return [ob]


def tooth_stand():
    """The small plinth the tooth stands on in the office (room displays:
    12 by 34 cm, a brass block in the middle, a brass plate at the front)."""
    wood = kit.material("plinth", _flat_noise(0x4a2e1d, 0x62402a, 40.0), 0.55)
    brass = kit.material("brass", _brass, 0.3)
    parts = [kit.rounded_box("plinth", wood, (0, 0.02, 0), (0.12, 0.04, 0.34), radius=0.006, segments=2),
             kit.rounded_box("block", brass, (0, 0.06, 0), (0.05, 0.05, 0.05), radius=0.004, segments=1),
             kit.rounded_box("plate", brass, (0, 0.022, 0.155), (0.08, 0.02, 0.004), radius=0.001, segments=1)]
    return parts


# ---------------------------------------------------------------- batch 4: fence piers

def _pier_concrete(nodes, links, co):
    """Cast concrete with rain streaks down the faces and a little moss low."""
    n = noise(nodes, links, co, 18.0, 6.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0x8a877c), (0.55, 0x9f9c90), (0.8, 0xb1ada0)])
    streak = noise(nodes, links, _scaled(nodes, links, co, (40.0, 40.0, 2.0)), 1.0, 3.0)
    col = mix(nodes, links, col, ramp(nodes, links, streak, [(0.0, 0x6c6a60)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", streak, 0.6), 0.45))
    pits = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 160.0, 1.0), 0.7)
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x5f5c53)]), math_node(nodes, links, "MULTIPLY", pits, 0.5))
    low = math_node(nodes, links, "MULTIPLY_ADD", axis(nodes, links, co, 2), -4.0, 1.4, clamp=True)
    moss = ramp(nodes, links, noise(nodes, links, co, 30.0, 4.0), [(0.35, 0x45502e), (0.65, 0x5d6a3a)])
    return mix(nodes, links, col, moss, math_node(nodes, links, "MULTIPLY", low, math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 9.0, 3.0), 0.45)))


def fence_pier():
    """A concrete pier under a fence post on a slope (places.zig), modeled
    38 cm square and 1 m tall from its foot: the game stretches the height
    from 20 cm under the ground to 15 cm over the panel's foot."""
    body = kit.rounded_box("pier", kit.material("concrete", _pier_concrete, 0.95), (0, 0.5, 0), (0.38, 1.0, 0.38), radius=0.018, segments=2)
    kit.settle(body)
    kit.displace(body, 0.002, 0.03, levels=1)
    return [body]


def fence_pier_collar():
    """The olive steel sleeve where the post meets the pier, origin at the
    pier's top (from 44 to 10 cm under it), 41 cm square, with bolt heads."""
    steel = kit.material("sleeve", _painted_steel((0x3e4833, 0x4d583f), 0.68), 0.5)
    parts = [kit.rounded_box("sleeve", steel, (0, -0.27, 0), (0.41, 0.34, 0.41), radius=0.01, segments=2)]
    for k in range(4):
        a = k * math.pi / 2
        s, c = math.sin(a), math.cos(a)
        for dx in (-0.12, 0.12):
            for y in (-0.36, -0.18):
                p = (c * 0.207 + s * dx, y, s * 0.207 - c * dx)
                q = (c * 0.219 + s * dx, y, s * 0.219 - c * dx)
                parts.append(kit.tube(f"bolt{k}{dx}{y}", steel, p, q, 0.014, 0.012, sides=6))
    return parts


PROPS.update({
    "fossil_tray_a": {"build": fossil_tray_a, "tris": 520, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.45, "view": (0.9, 40)},
    "fossil_tray_b": {"build": fossil_tray_b, "tris": 520, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.45, "view": (0.9, 40)},
    "incubator_egg": {"build": incubator_egg, "tris": 240, "size": 512, "sharp": 80, "ray": 0.004, "ao": 0.2, "ground": False, "roughness": 0.45, "view": (0.6, 15)},
    "hatchling": {"build": hatchling, "tris": 900, "size": 256, "sharp": 70, "ray": 0.006, "ao": 0.4, "roughness": 0.65, "view": (0.9, 25)},
    "journal": {"build": journal, "tris": 220, "size": 256, "sharp": 50, "ray": 0.003, "ao": 0.35, "view": (0.9, 50)},
    "tooth": {"build": tooth, "tris": 300, "size": 256, "sharp": 70, "ray": 0.01, "ao": 0.3, "ground": False, "roughness": 0.4, "view": (0.9, 10)},
    "tooth_stand": {"build": tooth_stand, "tris": 120, "size": 128, "sharp": 50, "ray": 0.003, "ao": 0.4, "view": (0.9, 30)},
    "fence_pier": {"build": fence_pier, "tris": 120, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.2, "ground": False, "view": (0.6, 15)},
    "fence_pier_collar": {"build": fence_pier_collar, "tris": 360, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.4, "ground": False, "roughness": 0.5, "view": (0.9, 20)},
})


# ---------------------------------------------------------------- bridges
# The posts, piles, braces, stair boards and piers of terrain.zig's bridges
# (`BridgePart`). Box parts are modeled at the code box's size, centered on
# the origin, and stretched by the game to each cell's size. Rods (pile, its
# weed and the brace) run up +Y from the origin and are stretched along it.
# The deck, beams, rails and curbs stay in the terrain mesh, so the wood here
# keeps close to their colors (posts 0x65452d, rails 0x835a3c).

def _bridge_wood(nodes, links, co, grain_axis):
    """Tarred timber, darker than fresh lumber: grain along one axis, dark
    checks, a little gray weathering."""
    scale = [10.0, 10.0, 10.0]
    scale[grain_axis] = 1.2
    grain = _scaled(nodes, links, co, tuple(scale))
    n = noise(nodes, links, grain, 6.0, 6.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0x4c3322), (0.5, 0x66472f), (0.72, 0x7c5839)])
    check = noise(nodes, links, _scaled(nodes, links, co, tuple(s * 3 for s in scale)), 6.0, 2.0)
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x2a1d14)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "LESS_THAN", check, 0.28), 0.75))
    gray = noise(nodes, links, co, 7.0, 3.0)
    return mix(nodes, links, col, ramp(nodes, links, gray, [(0.0, 0x77705f)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", gray, 0.62), 0.35))


def _wood_along(axis_index):
    def paint(nodes, links, co):
        return _bridge_wood(nodes, links, co, axis_index)
    return paint


def _iron(nodes, links, co):
    n = noise(nodes, links, co, 60.0, 3.0)
    return ramp(nodes, links, n, [(0.3, 0x2c2a27), (0.7, 0x4a3a2c)])


def _bolts(parts, mat, at, normal, spacing, n=2, r=0.016, h=0.012):
    """Hex bolt heads on a face: `at` the center, `normal` the face's game
    direction, `spacing` the offset between heads (a game vector)."""
    for i in range(n):
        k = i - (n - 1) / 2
        c = tuple(at[j] + spacing[j] * k for j in range(3))
        e = tuple(c[j] + normal[j] * h for j in range(3))
        parts.append(kit.tube(f"bolt{len(parts)}", mat, c, e, r, r * 0.9, sides=6))


def bridge_post():
    """A timber rail post, 10 cm square and 96 cm tall, centered: the rails
    (code strips) cross it at 54 cm and at the top."""
    wood = kit.material("post", _wood_along(2), 0.85)
    iron = kit.material("iron", _iron, 0.5)
    body = kit.rounded_box("post", wood, (0, 0, 0), (0.1, 0.96, 0.1), radius=0.008, segments=1)
    kit.settle(body)
    kit.displace(body, 0.0015, 0.015, levels=1)
    parts = [body]
    for y in (0.06, -0.42):
        _bolts(parts, iron, (0, y, 0.05), (0, 0, 1), (0, 0.04, 0))
        _bolts(parts, iron, (0, y, -0.05), (0, 0, -1), (0, 0.04, 0))
    return parts


def _round_timber(name, mat, length, r0, r1, sides=10):
    ob = kit.tube(name, mat, (0, 0, 0), (0, length, 0), r0, r1, sides=sides, rings=4,
                  bend=lambda t: (0.006 * math.sin(t * 5.1), 0, 0.005 * math.cos(t * 3.7)))
    kit.settle(ob)
    return ob


def bridge_pile():
    """A round tarred pile, 1 m up +Y from its foot (the game stretches it
    from the bed to under the beam), 32 cm across at the foot."""
    body = _round_timber("pile", kit.material("pile", _wood_along(2), 0.9), 1.0, 0.16, 0.14)
    kit.displace(body, 0.004, 0.03, levels=1)
    return [body]


def _slime(nodes, links, co):
    """Green weed and slime at the water line, a darker wet band low."""
    n = noise(nodes, links, co, 22.0, 5.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0x2c4430), (0.55, 0x3f5f42), (0.78, 0x5d7a4a)])
    up = axis(nodes, links, co, 2)
    dry = math_node(nodes, links, "MULTIPLY_ADD", up, 6.0, -1.0, clamp=True)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x6b6a4a)]), math_node(nodes, links, "MULTIPLY", dry, math_node(nodes, links, "GREATER_THAN", n, 0.5)))


def bridge_pile_weed():
    """The weed collar round a pile at the water line, 30 cm up +Y from 25
    cm under the surface: a ragged ring of slime over the pile."""
    mat = kit.material("weed", _slime, 0.6)
    ring = kit.tube("weed", mat, (0, 0, 0), (0, 0.3, 0), 0.178, 0.17, sides=12, rings=3,
                    bend=lambda t: (0, 0, 0))
    kit.settle(ring)
    kit.displace(ring, 0.012, 0.04, levels=2)
    parts = [ring]
    for i in range(5):
        a = i * 2 * math.pi / 5 + 0.4
        c, s = math.cos(a), math.sin(a)
        parts.append(kit.blob(f"clump{i}", mat, (c * 0.17, 0.08 + 0.04 * (i % 2), s * 0.17), (0.07, 0.1, 0.07), rough=0.3, subdiv=2, seed=i))
    return parts


def bridge_crossbeam():
    """The cap beam across a pile bent, 1.86 m long (the game stretches it
    to the bridge's width), with a bolt plate at each pile."""
    wood = kit.material("beam", _wood_along(0), 0.85)
    iron = kit.material("iron", _iron, 0.5)
    body = kit.rounded_box("beam", wood, (0, 0, 0), (1.86, 0.18, 0.12), radius=0.01, segments=1)
    kit.settle(body)
    kit.displace(body, 0.0015, 0.02, levels=1)
    parts = [body]
    for x in (-0.86, 0.86):
        parts.append(kit.rounded_box(f"plate{x}", iron, (x, 0, 0.062), (0.12, 0.14, 0.006), radius=0.002, segments=1))
        _bolts(parts, iron, (x, 0, 0.065), (0, 0, 1), (0, 0.07, 0))
    return parts


def bridge_brace():
    """A round sway brace, 1 m up +Y, 14 cm across; the game runs it
    diagonally between the piles."""
    body = _round_timber("brace", kit.material("brace", _wood_along(2), 0.9), 1.0, 0.07, 0.07, sides=8)
    kit.displace(body, 0.002, 0.03, levels=1)
    return [body]


def _plank_wood(nodes, links, co):
    """Worn tread boards: lighter where feet go, grain along X."""
    col = _bridge_wood(nodes, links, co, 0)
    wear = noise(nodes, links, _scaled(nodes, links, co, (1.0, 6.0, 1.0)), 3.0, 3.0)
    return mix(nodes, links, col, ramp(nodes, links, wear, [(0.0, 0x8c6a4a)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", wear, 0.55), 0.4))


def stair_tread():
    """A stair tread, 1.5 m by 28 cm by 6 cm: two boards with a gap, nail
    heads at the ends (the game stretches the width)."""
    wood = kit.material("tread", _plank_wood, 0.85)
    iron = kit.material("iron", _iron, 0.5)
    parts = []
    for z in (-0.071, 0.071):
        b = kit.rounded_box(f"board{z}", wood, (0, 0, z), (1.5, 0.06, 0.134), radius=0.006, segments=1)
        parts.append(b)
        for x in (-0.7, 0.7):
            for dz in (-0.03, 0.03):
                parts.append(kit.tube(f"nail{z}{x}{dz}", iron, (x, 0.03, z + dz), (x, 0.034, z + dz), 0.007, 0.006, sides=5))
    return parts


def stair_riser():
    """A riser board, 1.5 m by 20 cm by 3 cm (stretched to each rise)."""
    body = kit.rounded_box("riser", kit.material("riser", _wood_along(0), 0.85), (0, 0, 0), (1.5, 0.2, 0.03), radius=0.005, segments=1)
    kit.settle(body)
    kit.displace(body, 0.001, 0.02, levels=1)
    return [body]


def _galvanized(nodes, links, co):
    n = noise(nodes, links, co, 30.0, 5.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0x5f6466), (0.55, 0x777c7e), (0.8, 0x8d9193)])
    spang = noise(nodes, links, co, 140.0, 2.0)
    col = mix(nodes, links, col, ramp(nodes, links, spang, [(0.0, 0x9da1a2)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", spang, 0.6), 0.4))
    low = math_node(nodes, links, "MULTIPLY_ADD", axis(nodes, links, co, 2), -5.0, -1.2, clamp=True)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x5a4634)]), math_node(nodes, links, "MULTIPLY", low, 0.6))


def highway_post():
    """A galvanized guardrail post, 10 cm by 84 cm, centered: a square
    tube with a base plate and a cap, the rails (code) bolted on."""
    steel = kit.material("steel", _galvanized, 0.45)
    parts = [
        kit.rounded_box("post", steel, (0, 0, 0), (0.086, 0.8, 0.086), radius=0.006, segments=1),
        kit.rounded_box("plate", steel, (0, -0.41, 0), (0.1, 0.02, 0.1), radius=0.002, segments=1),
        kit.rounded_box("cap", steel, (0, 0.41, 0), (0.1, 0.02, 0.1), radius=0.003, segments=1),
    ]
    for p in parts:
        kit.settle(p)
    _bolts(parts, steel, (0, 0.2, -0.043), (0, 0, -1), (0, 0, 0), n=1, r=0.012)
    _bolts(parts, steel, (0, 0.36, -0.043), (0, 0, -1), (0, 0, 0), n=1, r=0.012)
    for x in (-0.03, 0.03):
        for z in (-0.03, 0.03):
            parts.append(kit.tube(f"anchor{x}{z}", steel, (x, -0.4, z), (x, -0.385, z), 0.008, 0.007, sides=6))
    return parts


def _pier_cast(nodes, links, co):
    """The highway pier's concrete: board-form lines and rain streaks. No
    moss: the game stretches these parts, and the weed band is its own."""
    n = noise(nodes, links, co, 18.0, 6.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0x86837a), (0.55, 0x99968a), (0.8, 0xaaa699)])
    streak = noise(nodes, links, _scaled(nodes, links, co, (40.0, 40.0, 2.0)), 1.0, 3.0)
    col = mix(nodes, links, col, ramp(nodes, links, streak, [(0.0, 0x6c6a60)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", streak, 0.6), 0.4))
    pits = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 160.0, 1.0), 0.7)
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x5f5c53)]), math_node(nodes, links, "MULTIPLY", pits, 0.5))
    lines = noise(nodes, links, _scaled(nodes, links, co, (0.4, 0.4, 14.0)), 1.0, 1.0)
    return mix(nodes, links, col, ramp(nodes, links, lines, [(0.0, 0x77746a)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", lines, 0.62), 0.3))


def _stadium(name, mat, w, h, d, sides=8, rings=1):
    """One solid with half-round ends on its short sides (x long), centered
    on the origin, y from -h/2 to h/2."""
    import bmesh
    outline = []
    for k, sx in ((0, 1), (1, -1)):
        for i in range(sides + 1):
            a = -math.pi / 2 + math.pi * i / sides + k * math.pi
            outline.append((sx * 0 + (w - d) / 2 * (1 if k == 0 else -1) + math.cos(a) * d / 2, math.sin(a) * d / 2))
    bm = bmesh.new()
    loops = []
    for r in range(rings + 1):
        y = -h / 2 + h * r / rings
        loops.append([bm.verts.new(kit.G(x, y, z)) for x, z in outline])
    n = len(outline)
    for r in range(rings):
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new((loops[r][i], loops[r][j], loops[r + 1][j], loops[r + 1][i]))
    bm.faces.new(loops[0])
    bm.faces.new(list(reversed(loops[-1])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return [kit._object(name, bm, mat)]


def pier_cap():
    """The highway pier's cap, 1.8 m by 40 cm by 60 cm, centered, with
    chamfered lower edges and bearing pads under the deck."""
    conc = kit.material("cap", _pier_cast, 0.95)
    body = kit.rounded_box("cap", conc, (0, 0, 0), (1.8, 0.4, 0.6), radius=0.04, segments=2)
    kit.settle(body)
    kit.displace(body, 0.002, 0.03, levels=1)
    parts = [body]
    pad = kit.material("pad", kit.flat(0x2a2826), 0.8)
    for x in (-0.6, 0.6):
        parts.append(kit.rounded_box(f"pad{x}", pad, (x, 0.205, 0), (0.22, 0.012, 0.3), radius=0.003, segments=1))
    return parts


def pier_column():
    """The highway pier's wall, 1 m by 50 cm with half-round ends and 1 m
    tall, centered: the game stretches it from the bed to the cap."""
    parts = _stadium("col", kit.material("col", _pier_cast, 0.95), 1.0, 1.0, 0.5)
    return parts


def pier_weed():
    """Weed and slime round the pier at the water line, 1.04 m by 30 cm by
    54 cm, centered, the same rounded shape as the column."""
    mat = kit.material("weed", _slime, 0.6)
    parts = _stadium("weed", mat, 1.04, 0.3, 0.54, sides=10, rings=3)
    for i in range(6):
        x = -0.25 + i * 0.1
        z = 0.27 if i % 2 == 0 else -0.27
        parts.append(kit.blob(f"clump{i}", mat, (x, -0.04 + 0.05 * (i % 3), z), (0.1, 0.12, 0.06), rough=0.3, subdiv=2, seed=i))
    return parts


PROPS.update({
    "bridge_post": {"build": bridge_post, "tris": 120, "size": 128, "sharp": 50, "ray": 0.006, "ao": 0.3, "ground": False, "view": (0.6, 15)},
    "bridge_pile": {"build": bridge_pile, "tris": 100, "size": 128, "sharp": 70, "ray": 0.008, "ao": 0.2, "ground": False, "view": (0.8, 15)},
    "bridge_pile_weed": {"build": bridge_pile_weed, "tris": 160, "size": 128, "sharp": 70, "ray": 0.02, "ao": 0.35, "ground": False, "roughness": 0.5, "view": (0.6, 25)},
    "bridge_crossbeam": {"build": bridge_crossbeam, "tris": 140, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.3, "ground": False, "view": (1.0, 25)},
    "bridge_brace": {"build": bridge_brace, "tris": 60, "size": 128, "sharp": 70, "ray": 0.006, "ao": 0.2, "ground": False, "view": (0.8, 15)},
    "stair_tread": {"build": stair_tread, "tris": 180, "size": 256, "sharp": 50, "ray": 0.006, "ao": 0.35, "ground": False, "view": (0.9, 40)},
    "stair_riser": {"build": stair_riser, "tris": 24, "size": 128, "sharp": 50, "ray": 0.004, "ao": 0.2, "ground": False, "view": (0.9, 20)},
    "highway_post": {"build": highway_post, "tris": 160, "size": 128, "sharp": 50, "ray": 0.006, "ao": 0.12, "ground": False, "roughness": 0.45, "view": (0.6, 20)},
    "pier_cap": {"build": pier_cap, "tris": 150, "size": 256, "sharp": 50, "ray": 0.008, "ao": 0.3, "ground": False, "view": (1.0, 25)},
    "pier_column": {"build": pier_column, "tris": 120, "size": 256, "sharp": 50, "ray": 0.008, "ao": 0.2, "ground": False, "view": (1.0, 20)},
    "pier_weed": {"build": pier_weed, "tris": 220, "size": 256, "sharp": 70, "ray": 0.02, "ao": 0.35, "ground": False, "roughness": 0.5, "view": (1.0, 25)},
})
