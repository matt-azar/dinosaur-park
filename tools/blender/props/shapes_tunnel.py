"""Batch 6 props: the dome tunnel's lining (passage.zig). Walls, floor
flags, ceiling, cable, arch posts and beam, the end lintel and the stair
steps. Registered into shapes.PROPS.

Game coordinates as in shapes.py (x, y up, z forward, meters). The game
fits most of these to each tunnel section with an affine frame, so each is
modeled on a 1.5 m run along +x from x = 0 and is symmetric about x = 0.75
(the game mirrors a section to keep its frame right-handed):

- tunnel_wall: one side wall, its face on z = 0, +z into the tunnel, 2.3 m.
- tunnel_floor, tunnel_ceiling: 1.5 m across (x) by 1.5 m along (z), the
  walking face on y = 0 (the ceiling's faces down).
- tunnel_cable: an iron conduit along x at the origin.
- tunnel_lintel: the striped board over each end, 0.395 m tall from y = 0.
- tunnel_beam: the arch's cross beam, centered, 1.5 m long.
- tunnel_post: one arch post on the floor (y = 0), 13.7 cm along x (out of
  the wall) by 14 cm along z, centered.
- tunnel_step: one stair step: the tread's top on y = 0 from z = 0 to 0.22
  (+z is down the stair), the riser above it at z = 0 up to 0.186 m, 1.1 m
  wide, centered on x.
"""

import kit
import shapes
from kit import axis, math_node, mix, noise, ramp
from shapes import _brass, _scaled

L = 1.5
HEIGHT = 2.3

PLASTER = 0xc9bda4
SKIRTING = 0x563725
TILE = 0x8c9b86
MOSS = 0x437063
TIMBER = 0x724a31
IRON = 0x383d39


def _fract_lines(nodes, links, value, period, width):
    """1 on a thin line every `period` along a scalar socket, else 0."""
    f = math_node(nodes, links, "FRACT", math_node(nodes, links, "DIVIDE", value, period))
    near = math_node(nodes, links, "MINIMUM", f, math_node(nodes, links, "SUBTRACT", 1.0, f))
    return math_node(nodes, links, "LESS_THAN", near, width / period)


def _plaster(nodes, links, co):
    """Lime plaster: softly mottled cream with faint trowel marks, darker
    with soot near the top."""
    n = noise(nodes, links, co, 2.5, 5.0, 0.5)
    col = ramp(nodes, links, n, [(0.35, 0xc2b59b), (0.5, 0xc9bda4), (0.65, 0xd0c5ad)])
    trowel = noise(nodes, links, _scaled(nodes, links, co, (1.0, 6.0, 2.5)), 4.0, 3.0)
    col = mix(nodes, links, col, ramp(nodes, links, trowel, [(0.0, 0xd6ccb6)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", trowel, 0.6), 0.25))
    y = axis(nodes, links, co, 2)
    top = math_node(nodes, links, "MULTIPLY_ADD", y, 4.0, -7.6, clamp=True)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x9d8f76)]), math_node(nodes, links, "MULTIPLY", top, 0.3))


def _tiles(base, light, size):
    """Glazed square tiles with pale grout and a little color variation per
    tile; the glaze darkens toward the floor."""
    def paint(nodes, links, co):
        x = axis(nodes, links, co, 0)
        y = axis(nodes, links, co, 2)
        cell = nodes.new("ShaderNodeTexVoronoi")
        cell.feature = "F1"
        cell.inputs["Scale"].default_value = 1.0
        snap = nodes.new("ShaderNodeVectorMath")
        snap.operation = "SNAP"
        links.new(co, snap.inputs[0])
        snap.inputs[1].default_value = (size, size, size)
        tile = noise(nodes, links, snap.outputs[0], 37.0, 1.0)
        col = ramp(nodes, links, tile, [(0.3, base), (0.7, light)])
        glaze = noise(nodes, links, co, 25.0, 4.0)
        col = mix(nodes, links, col, ramp(nodes, links, glaze, [(0.0, light)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", glaze, 0.62), 0.3))
        grout = math_node(nodes, links, "MAXIMUM", _fract_lines(nodes, links, x, size, 0.004), _fract_lines(nodes, links, y, size, 0.004))
        return mix(nodes, links, col, ramp(nodes, links, tile, [(0.0, 0xb9b3a2)]), grout)
    return paint


def _wood(grain_axis, stops=((0.3, 0x5e3c27), (0.55, 0x724a31), (0.78, 0x87593a))):
    """Varnished timber with grain along one Blender axis."""
    def paint(nodes, links, co):
        scale = [12.0, 12.0, 12.0]
        scale[grain_axis] = 1.0
        n = noise(nodes, links, _scaled(nodes, links, co, tuple(scale)), 5.0, 6.0, 0.6)
        col = ramp(nodes, links, n, list(stops))
        streak = noise(nodes, links, _scaled(nodes, links, co, tuple(s * 4 for s in scale)), 8.0, 2.0)
        return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x3b2617)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "LESS_THAN", streak, 0.3), 0.5))
    return paint


def _iron(nodes, links, co):
    n = noise(nodes, links, co, 40.0, 4.0)
    col = ramp(nodes, links, n, [(0.3, 0x2f3430), (0.7, 0x454b46)])
    rust = noise(nodes, links, co, 14.0, 5.0)
    return mix(nodes, links, col, ramp(nodes, links, rust, [(0.0, 0x5c3f2a)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", rust, 0.66), 0.5))


def _flag(nodes, links, co):
    """Sandstone flags: warm gray, worn paler down the middle where feet go,
    darker at the walls."""
    n = noise(nodes, links, co, 4.0, 6.0, 0.6)
    col = ramp(nodes, links, n, [(0.3, 0x948672), (0.55, 0xa69984), (0.8, 0xb3a690)])
    speck = noise(nodes, links, co, 120.0, 2.0)
    col = mix(nodes, links, col, ramp(nodes, links, speck, [(0.0, 0x6f6455)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", speck, 0.68), 0.5))
    x = axis(nodes, links, co, 0)
    edge = math_node(nodes, links, "ABSOLUTE", math_node(nodes, links, "SUBTRACT", x, L / 2))
    dark = math_node(nodes, links, "MULTIPLY_ADD", edge, 3.0, -1.6, clamp=True)
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x6e6252)]), math_node(nodes, links, "MULTIPLY", dark, 0.55))
    worn = math_node(nodes, links, "MULTIPLY_ADD", edge, -3.0, 1.0, clamp=True)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0xbdb19b)]), math_node(nodes, links, "MULTIPLY", worn, 0.3))


def _hazard(nodes, links, co):
    """Yellow and black slanted stripes on the lower part of the lintel,
    dark timber above."""
    x = axis(nodes, links, co, 0)
    y = axis(nodes, links, co, 2)
    s = math_node(nodes, links, "FRACT", math_node(nodes, links, "DIVIDE", math_node(nodes, links, "SUBTRACT", x, math_node(nodes, links, "MULTIPLY", y, 0.53)), 0.125))
    stripe = math_node(nodes, links, "LESS_THAN", s, 0.5)
    n = noise(nodes, links, co, 30.0, 4.0)
    yellow = ramp(nodes, links, n, [(0.3, 0xd9ae44), (0.7, 0xf1c653)])
    black = ramp(nodes, links, n, [(0.3, 0x2b2e2b), (0.7, 0x3a3e3a)])
    col = mix(nodes, links, black, yellow, stripe)
    chip = noise(nodes, links, co, 60.0, 5.0)
    col = mix(nodes, links, col, ramp(nodes, links, chip, [(0.0, 0x5a4a3a)]), math_node(nodes, links, "MULTIPLY", math_node(nodes, links, "GREATER_THAN", chip, 0.7), 0.7))
    band = math_node(nodes, links, "LESS_THAN", y, 0.205)
    return mix(nodes, links, ramp(nodes, links, n, [(0.3, 0x4a3020), (0.7, 0x5a3a27)]), col, band)


def _box(name, mat, lo, hi, hi_detail, radius=0.004):
    """An axis-aligned box from corner lo to corner hi (game)."""
    c = tuple((a + b) / 2 for a, b in zip(lo, hi))
    s = tuple(b - a for a, b in zip(lo, hi))
    ob = kit.rounded_box(name, mat, c, s, radius=radius if hi_detail else 0.0, segments=2 if hi_detail else 1)
    kit.settle(ob)
    return ob


# ---------------------------------------------------------------- wall

def _wall_parts(hi):
    plaster = kit.material("plaster", _plaster, 0.9)
    skirt = kit.material("skirting", _wood(0, ((0.3, 0x47291a), (0.6, 0x563725), (0.85, 0x664430))), 0.6)
    tiles = kit.material("tiles", _tiles(0x83927d, 0x9aa893, 0.15), 0.25)
    moss = kit.material("moss", _tiles(0x3b6457, 0x4d7b6d, 0.15), 0.2)
    brass = kit.material("brass", _brass, 0.35)
    timber = kit.material("timber", _wood(0), 0.6)
    p = [_box("plaster", plaster, (0, 0, -0.03), (L, HEIGHT, 0), hi, 0.002)]
    if hi:
        kit.displace(p[0], 0.0008, 0.3, levels=2)
    p.append(_box("skirt", skirt, (0, 0, 0), (L, 0.143, 0.02), hi))
    p.append(_box("tiles", tiles, (0, 0.143, 0), (L, 0.98, 0.012), hi, 0.002))
    p.append(_box("moss", moss, (0, 0.98, 0), (L, 1.12, 0.018), hi, 0.006))
    p.append(_box("strip", brass, (0, 1.135, 0), (L, 1.154, 0.007), hi, 0.002))
    p.append(_box("timber", timber, (0, 2.03, 0), (L, 2.28, 0.024), hi))
    # The brass handrail on two brackets, its ends meeting the next run's.
    p.append(kit.tube("rail", brass, (0, 0.86, 0.077), (L, 0.86, 0.077), 0.028, 0.028, sides=12 if hi else 6, caps=False))
    for x in (L / 4, 3 * L / 4):
        p.append(kit.tube(f"arm{x}", brass, (x, 0.83, 0.012), (x, 0.845, 0.06), 0.011, 0.011, sides=8 if hi else 4))
        if hi:
            p.append(kit.tube(f"rose{x}", brass, (x, 0.83, 0.012), (x, 0.83, 0.02), 0.03, 0.028, sides=12))
    return p


def tunnel_wall():
    return _wall_parts(True)


def tunnel_wall_game():
    return _wall_parts(False)


# ---------------------------------------------------------------- floor and ceiling

def _floor_parts(hi):
    stone = kit.material("flag", _flag, 0.85)
    if not hi:
        return [_box("slab", stone, (0, -0.06, 0), (L, 0, L), False)]
    p = [_box("bed", kit.material("bed", kit.flat(0x5e5446), 0.9), (0, -0.07, 0), (L, -0.012, L), True, 0.0)]
    # Two rows of flags across, the joints staggered; the run's first edge
    # is a joint, as the code's sunk groove was.
    gap = 0.008
    for row, (z0, z1) in enumerate(((0, 0.74), (0.74, L))):
        cuts = (0, 0.55, 1.02, L) if row == 0 else (0, 0.3, 0.86, L)
        for k in range(len(cuts) - 1):
            ob = _box(f"flag{row}{k}", stone, (cuts[k] + gap / 2, -0.05, z0 + gap / 2), (cuts[k + 1] - gap / 2, 0, z1 - gap / 2), True, 0.006)
            kit.displace(ob, 0.0015, 0.06, levels=2)
            p.append(ob)
    return p


def tunnel_floor():
    return _floor_parts(True)


def tunnel_floor_game():
    return _floor_parts(False)


def _ceiling_parts(hi):
    plaster = kit.material("ceil", _plaster, 0.9)
    timber = kit.material("batten", _wood(0), 0.6)
    p = [_box("ceiling", plaster, (0, 0, 0), (L, 0.04, L), hi, 0.002)]
    if hi:
        kit.displace(p[0], 0.0008, 0.3, levels=2)
    # Two battens across the run, a little proud of the plaster.
    for z in (L / 4, 3 * L / 4):
        p.append(_box(f"batten{z}", timber, (0, -0.035, z - 0.045), (L, 0, z + 0.045), hi))
    return p


def tunnel_ceiling():
    return _ceiling_parts(True)


def tunnel_ceiling_game():
    return _ceiling_parts(False)


# ---------------------------------------------------------------- cable

def _cable_parts(hi):
    iron = kit.material("conduit", _iron, 0.5)
    p = [kit.tube("conduit", iron, (0, 0, 0), (L, 0, 0), 0.024, 0.024, sides=10 if hi else 5, caps=False)]
    for x in (L / 4, 3 * L / 4):
        p.append(kit.tube(f"clip{x}", iron, (x - 0.012, 0, 0), (x + 0.012, 0, 0), 0.031, 0.031, sides=10 if hi else 5))
    return p


def tunnel_cable():
    return _cable_parts(True)


def tunnel_cable_game():
    return _cable_parts(False)


# ---------------------------------------------------------------- lintel

def _lintel_parts(hi):
    paint = kit.material("hazard", _hazard, 0.55)
    timber = kit.material("lintel_wood", _wood(0, ((0.3, 0x3f281a), (0.6, 0x4a3020), (0.85, 0x5a3a27))), 0.6)
    p = [_box("board", paint, (0, 0, 0), (L, 0.395, 0.012), hi, 0.003)]
    p.append(_box("cap", timber, (0, 0.215, 0.012), (L, 0.245, 0.03), hi))
    return p


def tunnel_lintel():
    return _lintel_parts(True)


def tunnel_lintel_game():
    return _lintel_parts(False)


# ---------------------------------------------------------------- arch

def _post_parts(hi):
    timber = kit.material("post", _wood(2), 0.6)
    skirt = kit.material("plinth", _wood(2, ((0.3, 0x47291a), (0.6, 0x563725), (0.85, 0x664430))), 0.6)
    brass = kit.material("collar", _brass, 0.35)
    iron = kit.material("strap", _iron, 0.5)
    p = [_box("post", timber, (-0.0685, -0.03, -0.07), (0.0685, 2.29, 0.07), hi, 0.008)]
    p.append(_box("plinth", skirt, (-0.082, 0, -0.085), (0.082, 0.208, 0.085), hi, 0.008))
    p.append(_box("collar", brass, (-0.09, 2.04, -0.09), (0.09, 2.14, 0.09), hi, 0.006))
    if hi:
        kit.displace(p[0], 0.0012, 0.04, levels=1)
        # An iron strap with two bolts, a little above the handrail.
        p.append(_box("strap", iron, (-0.071, 1.0, -0.073), (0.071, 1.05, 0.073), True, 0.002))
        for z in (-0.04, 0.04):
            p.append(kit.tube(f"bolt{z}", iron, (0.071, 1.025, z), (0.08, 1.025, z), 0.009, 0.008, sides=6))
            p.append(kit.tube(f"bolt_{z}", iron, (-0.071, 1.025, z), (-0.08, 1.025, z), 0.009, 0.008, sides=6))
    return p


def tunnel_post():
    return _post_parts(True)


def tunnel_post_game():
    return _post_parts(False)


def _beam_parts(hi):
    timber = kit.material("beam", _wood(0), 0.6)
    iron = kit.material("plate", _iron, 0.5)
    p = [_box("beam", timber, (-L / 2, -0.08, -0.07), (L / 2, 0.08, 0.07), hi, 0.008)]
    if hi:
        kit.displace(p[0], 0.0012, 0.04, levels=1)
        # Iron plates where the beam meets each post.
        for s in (-1, 1):
            x = s * (L / 2 - 0.09)
            for z in (-0.071, 0.071):
                p.append(_box(f"plate{s}{z}", iron, (x - 0.06, -0.07, z - 0.003), (x + 0.06, 0.07, z + 0.003), True, 0.002))
                zz = z + (0.004 if z > 0 else -0.004)
                for y in (-0.035, 0.035):
                    p.append(kit.tube(f"bolt{s}{z}{y}", iron, (x, y, z), (x, y, zz + (0.006 if z > 0 else -0.006)), 0.008, 0.007, sides=6))
    return p


def tunnel_beam():
    return _beam_parts(True)


def tunnel_beam_game():
    return _beam_parts(False)


# ---------------------------------------------------------------- stair

RISE = 0.186
RUN = 0.22
STAIR_HALF = 0.55


def _step_parts(hi):
    tread = kit.material("tread", _wood(0, ((0.3, 0x5e3c27), (0.55, 0x724a31), (0.8, 0x8a6142))), 0.7)
    riser = kit.material("riser", _wood(0, ((0.3, 0x47291a), (0.6, 0x563725), (0.85, 0x664430))), 0.7)
    brass = kit.material("nosing", _brass, 0.3)
    w = STAIR_HALF
    p = [_box("tread", tread, (-w, -0.035, 0), (w, 0, RUN), hi, 0.004),
         _box("riser", riser, (-w, 0, -0.012), (w, RISE, 0.0), hi, 0.003),
         _box("nosing", brass, (-w + 0.02, 0, RUN - 0.035), (w - 0.02, 0.004, RUN - 0.004), hi, 0.0015)]
    if hi:
        kit.displace(p[0], 0.001, 0.04, levels=1)
        # Grip grooves in the brass nosing.
        groove = kit.material("groove", kit.flat(0x6a4c22), 0.5)
        for k in range(3):
            z = RUN - 0.03 + k * 0.009
            p.append(_box(f"groove{k}", groove, (-w + 0.03, 0.0035, z), (w - 0.03, 0.0045, z + 0.003), True, 0.0))
    return p


def tunnel_step():
    return _step_parts(True)


def tunnel_step_game():
    return _step_parts(False)


_COMMON = {"sharp": 50, "ray": 0.008, "ground": False}

shapes.PROPS.update({
    "tunnel_wall": {"build": tunnel_wall, "game": tunnel_wall_game, "tris": 150, "size": 512, "ao": 0.4, "view": (1.6, 20), **_COMMON},
    "tunnel_floor": {"build": tunnel_floor, "game": tunnel_floor_game, "tris": 12, "size": 512, "ao": 0.35, "view": (1.4, 55), **_COMMON},
    "tunnel_ceiling": {"build": tunnel_ceiling, "game": tunnel_ceiling_game, "tris": 40, "size": 256, "ao": 0.35, "view": (1.4, 30), **_COMMON},
    "tunnel_cable": {"build": tunnel_cable, "game": tunnel_cable_game, "tris": 60, "size": 128, "ao": 0.2, "roughness": 0.5, "view": (1.0, 20), **_COMMON},
    "tunnel_lintel": {"build": tunnel_lintel, "game": tunnel_lintel_game, "tris": 24, "size": 256, "ao": 0.3, "view": (1.2, 15), **_COMMON},
    "tunnel_post": {"build": tunnel_post, "game": tunnel_post_game, "tris": 40, "size": 256, "ao": 0.35, "view": (1.4, 20), **_COMMON},
    "tunnel_beam": {"build": tunnel_beam, "game": tunnel_beam_game, "tris": 12, "size": 256, "ao": 0.3, "view": (1.2, 25), **_COMMON},
    "tunnel_step": {"build": tunnel_step, "game": tunnel_step_game, "tris": 36, "size": 256, "ao": 0.35, "view": (0.9, 35), **_COMMON},
})
