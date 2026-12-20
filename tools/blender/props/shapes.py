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
    base = ramp(nodes, links, n, [(0.3, 0x7a7466), (0.5, 0x9a9282), (0.72, 0xb3aa96)])
    lichen = noise(nodes, links, co, 6.0, 3.0)
    lichen = math_node(nodes, links, "GREATER_THAN", lichen, 0.64)
    base = mix(nodes, links, base, ramp(nodes, links, noise(nodes, links, co, 30.0), [(0.4, 0x8a8a5a), (0.7, 0xa8a070)]), math_node(nodes, links, "MULTIPLY", lichen, 0.35))
    if not soot:
        return base
    # Soot on the side that faces the fire and on the top.
    r = radial(nodes, links, co)
    inner = math_node(nodes, links, "MULTIPLY_ADD", r, -6.0, 2.5)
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
