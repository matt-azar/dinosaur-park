"""Batch 5 props: the helicopter minigun (mount, body and spinning barrels),
the office monitor's vent strip and power light, and the utility trucks'
cutaway pillars and headliner. Registered into shapes.PROPS.

Game coordinates as in shapes.py (x, y up, z forward, meters).
"""

import math

import kit
import shapes
from kit import math_node, mix, noise, ramp
from shapes import _box, _framed, _painted_steel, _scaled, _vinyl


# ---------------------------------------------------------------- minigun

# story_gun.zig: the gun turns about its swivel. The model frame is x to the
# gun's left, y up, z along the barrels, origin at the swivel.

def _parkerized(base):
    """Dull phosphate-finished steel with oily dark streaks along z."""
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 70.0, 5.0)
        col = ramp(nodes, links, n, [(0.3, base[0]), (0.7, base[1])])
        streak = noise(nodes, links, _scaled(nodes, links, co, (40.0, 3.0, 40.0)), 1.0, 3.0)
        streak = math_node(nodes, links, "GREATER_THAN", streak, 0.62)
        oil = ramp(nodes, links, n, [(0.0, 0x1c1e1e)])
        return mix(nodes, links, col, oil, math_node(nodes, links, "MULTIPLY", streak, 0.45))
    return paint


def _soot(base):
    """Barrel steel darkening toward the muzzle (Blender -y is game +z)."""
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 90.0, 4.0)
        col = ramp(nodes, links, n, [(0.3, base[0]), (0.7, base[1])])
        along = math_node(nodes, links, "MULTIPLY", kit.axis(nodes, links, co, 1), -1.0)
        burnt = math_node(nodes, links, "MULTIPLY_ADD", along, 3.0, -2.2, clamp=True)
        return mix(nodes, links, col, ramp(nodes, links, noise(nodes, links, co, 40.0, 3.0), [(0.3, 0x161414), (0.7, 0x2a2522)]), burnt)
    return paint


def _barrel_parts(hi):
    steel = kit.material("barrel", _soot((0x343838, 0x434848)), 0.45)
    clamp = kit.material("clamp", _parkerized((0x666d6e, 0x7a8182)), 0.5)
    dark = kit.material("bore", kit.flat(0x0e0d0d), 0.9)
    sides = 10 if hi else 6
    parts = []
    for i in range(6):
        a = math.pi * i / 3
        x, y = 0.0675 * math.cos(a), 0.0675 * math.sin(a)
        parts.append(kit.tube(f"barrel{i}", steel, (x, y, 0.0), (x, y, 1.05), 0.021, 0.019, sides=sides))
        if hi:
            # Muzzle crown and bore.
            parts.append(kit.tube(f"crown{i}", steel, (x, y, 1.03), (x, y, 1.052), 0.023, 0.022, sides=sides))
            parts.append(kit.tube(f"bore{i}", dark, (x, y, 1.045), (x, y, 1.0535), 0.009, 0.009, sides=8))
    # The spindle the barrels turn on, and two clamps holding them.
    parts.append(kit.tube("spindle", clamp, (0, 0, 0.0), (0, 0, 0.93), 0.03, 0.026, sides=sides))
    for k, z in enumerate((0.4, 0.88)):
        ring = kit.tube(f"clamp{k}", clamp, (0, 0, z), (0, 0, z + 0.046), 0.1, 0.1, sides=18 if hi else 12)
        parts.append(ring)
        if hi:
            for i in range(6):
                a = math.pi * i / 3 + math.pi / 6
                parts.append(kit.tube(f"bolt{k}{i}", clamp, (0.092 * math.cos(a), 0.092 * math.sin(a), z - 0.004),
                                      (0.092 * math.cos(a), 0.092 * math.sin(a), z + 0.05), 0.008, 0.008, sides=6))
    # Rotor drum at the breech, inside the housing's front.
    parts.append(kit.tube("drum", clamp, (0, 0, -0.02), (0, 0, 0.17), 0.105, 0.105, sides=18 if hi else 12))
    return parts


def minigun_barrels():
    return _barrel_parts(True)


def minigun_barrels_game():
    return _barrel_parts(False)


def _body_parts(hi):
    housing = kit.material("housing", _parkerized((0x50585a, 0x5f6769)), 0.5)
    motor = kit.material("motor", _painted_steel((0x56634a, 0x67755a), 0.74), 0.55)
    dark = kit.material("dark", _parkerized((0x2b2e2e, 0x363a3a)), 0.5)
    chute = kit.material("chute", _vinyl((0x2f342c, 0x3c4237)), 0.6)
    n = 20 if hi else 12
    parts = [kit.tube("housing", housing, (0, 0, -0.33), (0, 0, 0.15), 0.13, 0.12, sides=n),
             kit.tube("rearcap", dark, (0, 0, -0.37), (0, 0, -0.33), 0.09, 0.125, sides=n),
             kit.tube("bearing", dark, (0, 0, 0.15), (0, 0, 0.175), 0.115, 0.11, sides=n)]
    # The drive motor on the gun's right (-x), joined by a gear case.
    parts.append(kit.tube("motor", motor, (-0.19, 0, -0.27), (-0.19, 0, 0.1), 0.1, 0.09, sides=16 if hi else 10))
    parts.append(kit.tube("motorcap", dark, (-0.19, 0, -0.30), (-0.19, 0, -0.27), 0.07, 0.095, sides=16 if hi else 10))
    parts.append(_box("gearcase", dark, (-0.11, 0.0, 0.04), (0.12, 0.12, 0.14), hi, 0.015))
    # The pivot block under the mount and the delinking feeder on the left.
    parts.append(_box("pivot", dark, (0, 0.13, -0.06), (0.13, 0.06, 0.16), hi, 0.012))
    parts.append(_box("feeder", housing, (0.15, 0.03, -0.12), (0.08, 0.12, 0.2), hi, 0.012))
    # The ammunition chute: a flexible belt track bending up and back.
    parts.append(kit.tube("chute", chute, (0.17, 0.09, -0.12), (0.16, 0.36, -0.46), 0.04, 0.04, sides=8 if hi else 6, rings=6 if hi else 3,
                          bend=lambda t: (0.03 * math.sin(t * math.pi), -0.08 * math.sin(t * math.pi), 0.0)))
    if hi:
        for i in range(8):
            t = (i + 0.5) / 8
            z = -0.12 - 0.34 * t
            y = 0.09 + 0.27 * t - 0.08 * math.sin(t * math.pi)
            x = 0.17 - 0.01 * t + 0.03 * math.sin(t * math.pi)
            parts.append(kit.tube(f"link{i}", dark, (x, y - 0.006, z + 0.006), (x, y + 0.006, z - 0.006), 0.045, 0.045, sides=8))
        for i in range(4):
            a = math.pi / 4 + i * math.pi / 2
            parts.append(kit.tube(f"screw{i}", dark, (0.1 * math.cos(a), 0.1 * math.sin(a), -0.375), (0.1 * math.cos(a), 0.1 * math.sin(a), -0.365), 0.008, 0.008, sides=6))
        for k, z in enumerate((-0.25, -0.1, 0.05)):
            parts.append(kit.tube(f"band{k}", dark, (0, 0, z), (0, 0, z + 0.012), 0.132, 0.131, sides=n))
        for k, z in enumerate((-0.2, -0.05)):
            parts.append(kit.tube(f"fin{k}", dark, (-0.19, 0, z), (-0.19, 0, z + 0.01), 0.104, 0.104, sides=16))
    return parts


def minigun_body():
    return _body_parts(True)


def minigun_body_game():
    return _body_parts(False)


def _mount_parts(hi):
    steel = kit.material("mount", _painted_steel((0x777c7d, 0x8a8f90), 0.76), 0.5)
    dark = kit.material("dark", _parkerized((0x2b2e2e, 0x363a3a)), 0.5)
    n = 16 if hi else 10
    parts = [kit.tube("post", steel, (0, 0.05, 0), (0, 0.36, 0), 0.09, 0.09, sides=n),
             kit.tube("ring", dark, (0, 0.16, 0), (0, 0.19, 0), 0.105, 0.105, sides=n),
             kit.tube("flange", steel, (0, 0.36, 0), (0, 0.39, 0), 0.16, 0.16, sides=n),
             kit.tube("turntable", dark, (0, 0.0, 0), (0, 0.05, 0), 0.08, 0.11, sides=n)]
    if hi:
        for i in range(6):
            a = 2 * math.pi * i / 6
            parts.append(kit.tube(f"bolt{i}", dark, (0.13 * math.cos(a), 0.355, 0.13 * math.sin(a)), (0.13 * math.cos(a), 0.37, 0.13 * math.sin(a)), 0.012, 0.012, sides=6))
    return parts


def minigun_mount():
    return _mount_parts(True)


def minigun_mount_game():
    return _mount_parts(False)


# ---------------------------------------------------------------- office monitor

# workstation.zig hardware(): the vent slots and power light on the HQ
# computer's lower edge, in the room's axes about the screen's center (the
# screen faces +x). The housing curves a little, so the strip turns 0.035
# rad: x moves 0.14 mm for each 4 mm slot step toward -z.

VENT_Z = (0.069 - 0.003, 0.109 + 0.003)
VENT_ZC = (VENT_Z[0] + VENT_Z[1]) / 2
VENT_C = (-0.009 + (0.109 - VENT_ZC) * 0.035, -0.121, VENT_ZC)
VENT_DIR = (-0.035, 0.0, 1.0)


def _plastic(base):
    def paint(nodes, links, co):
        n = noise(nodes, links, co, 400.0, 3.0)
        return ramp(nodes, links, n, [(0.3, base[0]), (0.7, base[1])])
    return paint


def _vent_parts(hi):
    shell = kit.material("shell", _plastic((0xb3aa93, 0xc2b9a2)), 0.6)
    slot = kit.material("slot", kit.flat(0x2a2620), 0.9)
    bezel = kit.material("bezel", _plastic((0x5a5547, 0x666051)), 0.5)
    lamp = kit.material("lamp", kit.flat(0x8cf054), 0.3)
    span = VENT_Z[1] - VENT_Z[0]
    d = math.hypot(VENT_DIR[0], VENT_DIR[2])
    Z = (VENT_DIR[0] / d, 0.0, VENT_DIR[2] / d)
    X = (Z[2], 0.0, -Z[0])
    local = []
    if hi:
        # A dark recess behind twelve molded bars: eleven slots between them.
        local.append(_box("back", slot, (-0.0004, 0, 0), (0.0008, 0.0075, span), True, 0.0002))
        for i in range(12):
            z = -0.022 + i * 0.004
            local.append(_box(f"bar{i}", shell, (0.0002, 0, z), (0.0016, 0.0075, 0.0026), True, 0.0003))
        for k in (-1, 1):
            local.append(_box(f"rail{k}", shell, (0.0002, k * 0.0034, 0), (0.0016, 0.0012, span), True, 0.0003))
    else:
        local.append(_box("strip", shell, (0.0, 0, 0), (0.0016, 0.0075, span), False))
    out = [_framed(p, VENT_C, X, (0.0, 1.0, 0.0), Z) for p in local]
    # The power light: a dark bezel and a green lens just proud of it.
    light = -0.0085
    out.append(_box("ledbezel", bezel, (light, -0.121, -0.105), (0.0016, 0.0048, 0.010), hi, 0.0005))
    out.append(_box("lens", lamp, (light + 0.0009, -0.121, -0.105), (0.0005, 0.0028, 0.0085), hi, 0.0002))
    return out


def monitor_vents():
    return _vent_parts(True)


def monitor_vents_game():
    return _vent_parts(False)


# ---------------------------------------------------------------- truck cab frame

# cockpit.zig frame(): with the owner at the wheel the cab's windows are cut
# open, and the pillars and headliner stand in for the shell. Modeled about
# the dash point (0, sill, front pillar foot) like cab_dash, one model for
# each truck's window figures (cockpit.windows: sill, lintel, rear edge,
# bottom of the front pillar).

WINDOWS = {
    "maintenance": (1.55, 2.20, -0.37, 1.05),
    "old_truck": (1.465, 2.02, -0.51, 0.82),
}
TRIMS = {
    "maintenance": (0x3c4a4f, 0x48565b),  # code 0x435156
    "old_truck": (0x3f5142, 0x4b5d4e),  # code 0x465849
}


def _headliner(nodes, links, co):
    """Pale gray vinyl with a fine pinhole pattern and a few stains."""
    n = noise(nodes, links, co, 12.0, 4.0)
    col = ramp(nodes, links, n, [(0.3, 0x6e6a62), (0.7, 0x7b766d)])
    holes = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 600.0, 1.0), 0.7)
    col = mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x4e4b46)]), math_node(nodes, links, "MULTIPLY", holes, 0.5))
    stain = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 5.0, 3.0), 0.66)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x5c5446)]), math_node(nodes, links, "MULTIPLY", stain, 0.35))


def _cab_frame_parts(role, hi):
    w = WINDOWS[role]
    trim = kit.material("trim", _painted_steel(TRIMS[role], 0.72), 0.55)
    rubber = kit.material("rubber", _vinyl((0x1f1f21, 0x2a2a2c)), 0.8)
    liner = kit.material("liner", _headliner, 0.9)
    chrome = kit.material("chrome", _painted_steel((0x9a9a94, 0xb4b3ab), 0.85), 0.3)
    lens = kit.material("lens", _plastic((0xd8d2bf, 0xe6e0cc)), 0.3)
    sill, top = 0.0, w[1] - w[0]  # dash-relative heights
    front = (w[3] - 0.38 * top) - w[3]  # lintel's front, dash-relative z
    span = (w[3] - 0.38 * top) - w[2] + 0.09
    middle = front + 0.04 - span / 2
    n = 12 if hi else 8
    parts = []
    for side in (-0.728, 0.728):
        a = (side, sill, 0.0)
        b = (side, top, -top * 0.38)
        parts.append(kit.tube(f"pillar{side}", trim, a, b, 0.052, 0.045, sides=n))
        # The door seal along the pillar's rear edge.
        parts.append(kit.tube(f"seal{side}", rubber, (a[0] + math.copysign(0.012, side), a[1] + 0.03, a[2] - 0.035),
                              (b[0] + math.copysign(0.012, side), b[1] - 0.03, b[2] - 0.035), 0.02, 0.018, sides=6 if hi else 4))
    # The headliner panel, its front seal and the side rails.
    liner_box = _box("headliner", liner, (0, top + 0.014, middle), (1.73, 0.04, span), hi, 0.015)
    if hi:
        kit.displace(liner_box, 0.002, 0.08, levels=1)
    parts.append(liner_box)
    parts.append(_box("lintel", trim, (0, top - 0.018, front), (1.58, 0.037, 0.072), hi, 0.01))
    parts.append(_box("frontseal", rubber, (0, top - 0.04, front + 0.01), (1.5, 0.012, 0.03), hi, 0.004))
    for sign in (-1, 1):
        parts.append(_box(f"roofrail{sign}", rubber, (sign * 0.764, top - 0.014, middle), (0.060, 0.056, span), hi, 0.012))
        parts.append(_box(f"sillrail{sign}", trim, (sign * 0.789, sill + 0.01, middle), (0.061, 0.055, span), hi, 0.012))
        # Sun visors folded flat against the headliner.
        parts.append(_box(f"visor{sign}", liner, (sign * 0.36, top - 0.018, front - 0.17), (0.46, 0.022, 0.16), hi, 0.01))
        parts.append(kit.tube(f"visorrod{sign}", chrome, (sign * 0.12, top - 0.006, front - 0.095), (sign * 0.6, top - 0.006, front - 0.095), 0.006, 0.006, sides=6 if hi else 4))
    # A dome light in the middle of the roof and a grab handle on the
    # passenger's pillar side rail.
    parts.append(_box("dome", trim, (0, top - 0.004, middle - 0.1), (0.2, 0.02, 0.1), hi, 0.008))
    parts.append(_box("domelens", lens, (0, top - 0.016, middle - 0.1), (0.16, 0.012, 0.07), hi, 0.005))
    parts.append(kit.tube("grab", rubber, (-0.74, top - 0.06, middle + 0.12), (-0.74, top - 0.06, middle - 0.12), 0.012, 0.012, sides=6 if hi else 4,
                          rings=4 if hi else 2, bend=lambda t: (0.035 * math.sin(t * math.pi), -0.03 * math.sin(t * math.pi), 0.0)))
    if hi:
        for side in (-0.728, 0.728):
            for k in range(3):
                t = 0.2 + 0.3 * k
                parts.append(kit.tube(f"rivet{side}{k}", chrome, (side - math.copysign(0.045, side), top * t, -top * 0.38 * t),
                                      (side - math.copysign(0.051, side), top * t, -top * 0.38 * t), 0.006, 0.006, sides=6))
    return parts


def cab_frame(role):
    return lambda: _cab_frame_parts(role, True)


def cab_frame_game(role):
    return lambda: _cab_frame_parts(role, False)


shapes.PROPS.update({
    "minigun_mount": {"build": minigun_mount, "game": minigun_mount_game, "tris": 160, "size": 128, "sharp": 50, "ray": 0.008, "ao": 0.35, "ground": False, "roughness": 0.5, "view": (0.9, 20)},
    "minigun_body": {"build": minigun_body, "game": minigun_body_game, "tris": 520, "size": 256, "sharp": 50, "ray": 0.012, "ao": 0.4, "ground": False, "roughness": 0.5, "view": (0.8, 25)},
    "minigun_barrels": {"build": minigun_barrels, "game": minigun_barrels_game, "tris": 340, "size": 256, "sharp": 50, "ray": 0.01, "ao": 0.4, "ground": False, "roughness": 0.45, "view": (0.8, 25)},
    "monitor_vents": {"build": monitor_vents, "game": monitor_vents_game, "tris": 40, "size": 128, "sharp": 50, "ray": 0.0015, "ao": 0.2, "ground": False, "roughness": 0.5, "view": (1.0, 20)},
    "cab_frame_maintenance": {"build": cab_frame("maintenance"), "game": cab_frame_game("maintenance"), "tris": 700, "size": 512, "sharp": 45, "ray": 0.008, "ao": 0.4, "ground": False, "view": (1.3, 40)},
    "cab_frame_old_truck": {"build": cab_frame("old_truck"), "game": cab_frame_game("old_truck"), "tris": 700, "size": 512, "sharp": 45, "ray": 0.008, "ao": 0.4, "ground": False, "view": (1.3, 40)},
})
