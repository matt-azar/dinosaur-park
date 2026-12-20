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
GREEN = (0x37412f, 0x46513c)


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
    bar = kit.material("bar", _painted_steel((0x50564d, 0x5e645a), 0.62), 0.5)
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
    bar = kit.material("bar", _painted_steel((0x50564d, 0x5e645a), 0.62), 0.5)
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
