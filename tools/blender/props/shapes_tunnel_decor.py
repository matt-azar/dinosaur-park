"""Batch 6 props: the dome tunnel's enamel prints, direction boards, wall
lanterns and ceiling lights (passage.zig: Print, light, the lantern in
lining). Registered into shapes.PROPS.

Game coordinates as in shapes.py (x, y up, z forward, meters). The wall
pieces sit with their origin on the wall surface, +z out of the wall into
the tunnel, +x along it. Nothing goes behind z = 0. The ceiling light hangs
down from its origin on the ceiling plane: nothing goes above y = 0.

The enamel faces are painted with PIL (crisp flat motifs, a little chipping
at the edges) and read by the plates through an image texture in object
space, so the bake picks them up like any other paint.
"""

import math
import os
import random

import bmesh
import bpy
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import kit
import shapes
from kit import math_node, mix, noise, ramp
from shapes import _box, _brass, _painted_steel, _scaled

PAINT_DIR = "/tmp/tunnel_decor_paint"

TIMBER = 0x724a31
CREAM = 0xffedc2
BRASS = 0xcc9345
IRON = 0x383d39

# Layer depths shared by the prints and boards: a timber frame 3 cm deep,
# the cream enamel plate on it and the colored field on that, which stands
# 1.3 cm proud of the frame.
FRAME_Z = 0.03
PLATE_Z = 0.037
FIELD_Z = 0.043


def _rgb(hx):
    return ((hx >> 16) & 255, (hx >> 8) & 255, hx & 255)


# ---------------------------------------------------------------- shared paint

def _timber_grain(along):
    """Stained, varnished timber around the code's 0x724a31, grain along
    Blender axis `along` (0 x, 2 z = game y)."""
    scale = tuple(80.0 if i == along else 7.0 for i in range(3))

    def paint(nodes, links, co):
        n = noise(nodes, links, _scaled(nodes, links, co, scale), 1.0, 5.0, 0.6)
        col = ramp(nodes, links, n, [(0.3, 0x5c3a25), (0.5, 0x724a31), (0.72, 0x87593a)])
        wear = math_node(nodes, links, "GREATER_THAN", noise(nodes, links, co, 14.0, 3.0), 0.64)
        return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0x8e6a4a)]), math_node(nodes, links, "MULTIPLY", wear, 0.35))
    return paint


def _iron_paint(nodes, links, co):
    return _painted_steel((0x323733, 0x3f4541), 0.74)(nodes, links, co)


def _decal(path, w, h):
    """An image laid over game x (width w) and game y (height h), centered on
    the object's origin."""
    def paint(nodes, links, co):
        s = nodes.new("ShaderNodeSeparateXYZ")
        links.new(co, s.inputs[0])
        u = math_node(nodes, links, "MULTIPLY_ADD", s.outputs[0], 1.0 / w, 0.5)
        v = math_node(nodes, links, "MULTIPLY_ADD", s.outputs[2], 1.0 / h, 0.5)
        c = nodes.new("ShaderNodeCombineXYZ")
        links.new(u, c.inputs[0])
        links.new(v, c.inputs[1])
        t = nodes.new("ShaderNodeTexImage")
        t.image = bpy.data.images.load(path)
        t.extension = "EXTEND"
        t.interpolation = "Cubic"
        links.new(c.outputs[0], t.inputs[0])
        return t.outputs["Color"]
    return paint


# ---------------------------------------------------------------- enamel painting

class Plate:
    """A painted enamel plate: w x h meters, drawn supersampled."""

    PX = 1600  # pixels a meter before supersampling
    SS = 3

    def __init__(self, w, h, border, field_w, field_h):
        self.w, self.h = w, h
        self.W = int(round(w * self.PX)) * self.SS
        self.H = int(round(h * self.PX)) * self.SS
        self.img = Image.new("RGB", (self.W, self.H), _rgb(CREAM))
        self.d = ImageDraw.Draw(self.img)
        self.fw, self.fh = field_w, field_h
        self.border = border

    def p(self, x, y):
        return ((x / self.w + 0.5) * self.W, (0.5 - y / self.h) * self.H)

    def poly(self, pts, color):
        self.d.polygon([self.p(*q) for q in pts], fill=_rgb(color))

    def rect(self, x0, y0, x1, y1, color):
        self.poly([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], color)

    def field(self, color):
        self.rect(-self.fw / 2, -self.fh / 2, self.fw / 2, self.fh / 2, color)

    def save(self, name, seed, soften):
        """soften: meters of blur, about one baked texel, so the bake's
        single sample a texel lands on a smooth edge instead of a stair."""
        rng = random.Random(seed)
        img = self.img.resize((self.W // self.SS, self.H // self.SS), Image.LANCZOS)
        img = img.filter(ImageFilter.GaussianBlur(soften * self.PX))
        a = np.asarray(img).astype(np.float32) / 255.0
        H, W = a.shape[:2]
        nrng = np.random.default_rng(rng.randrange(1 << 30))
        # Soft, low-frequency mottling of the enamel (a few values, no grain).
        mot = Image.fromarray((nrng.random((6, 8)) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)
        mot = np.asarray(mot).astype(np.float32)[..., None] / 255.0
        a *= 0.965 + 0.06 * mot
        # Grime settling toward the lower edge.
        yy = np.linspace(0, 1, H)[:, None, None]
        a *= 1.0 - 0.07 * np.clip((yy - 0.75) / 0.25, 0, 1)
        # Chips at the plate's edge and a few at the field's edge: dark steel
        # with a rusty ring.
        chips = Image.new("L", (W, H), 0)
        rings = Image.new("L", (W, H), 0)
        dc, dr = ImageDraw.Draw(chips), ImageDraw.Draw(rings)
        px = W / self.w

        def chip(x, y, r):
            cx, cy = (x / self.w + 0.5) * W, (0.5 - y / self.h) * H
            pts = []
            for k in range(9):
                ang = 2 * math.pi * k / 9 + rng.uniform(-0.2, 0.2)
                rr = r * px * rng.uniform(0.55, 1.15)
                pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang) * rng.uniform(0.6, 1.0)))
            dr.polygon([(cx + (qx - cx) * 1.6, cy + (qy - cy) * 1.6) for qx, qy in pts], fill=255)
            dc.polygon(pts, fill=255)

        def edge_point(w, h, inset):
            side = rng.randrange(4)
            t = rng.uniform(-0.5, 0.5)
            if side == 0:
                return t * w, h / 2 - inset
            if side == 1:
                return t * w, -h / 2 + inset
            if side == 2:
                return w / 2 - inset, t * h
            return -w / 2 + inset, t * h

        for _ in range(9):
            x, y = edge_point(self.w, self.h, rng.uniform(0.0, 0.006))
            chip(x, y, rng.uniform(0.003, 0.007))
        for corner in range(4):
            if rng.random() < 0.6:
                sx, sy = (1 if corner & 1 else -1), (1 if corner & 2 else -1)
                chip(sx * self.w / 2, sy * self.h / 2, rng.uniform(0.006, 0.01))
        for _ in range(3):
            x, y = edge_point(self.fw, self.fh, rng.uniform(-0.002, 0.003))
            chip(x, y, rng.uniform(0.002, 0.004))
        rings = np.asarray(rings.filter(ImageFilter.GaussianBlur(1.5))).astype(np.float32)[..., None] / 255.0
        chips = np.asarray(chips.filter(ImageFilter.GaussianBlur(0.6))).astype(np.float32)[..., None] / 255.0
        rust = np.array(_rgb(0x7a4a2c), np.float32) / 255.0
        steel = np.array(_rgb(0x2e2b27), np.float32) / 255.0
        a = a * (1 - 0.45 * rings) + rust * 0.45 * rings
        a = a * (1 - chips) + steel * chips
        os.makedirs(PAINT_DIR, exist_ok=True)
        path = os.path.join(PAINT_DIR, name + ".png")
        Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(path)
        return path


def _oval(cx, cy, rx, ry, lean=0.0, n=40):
    """passage.zig Print.oval: an ellipse whose rows shift by lean * dy."""
    pts = []
    for k in range(n):
        a = 2 * math.pi * k / n
        dy = math.sin(a) * ry
        pts.append((cx + rx * math.cos(a) + dy * lean, cy + dy))
    return pts


def _egg(cx, cy, rx, ry, tilt, n=48):
    """An egg: the upper half narrower. tilt in radians, clockwise positive."""
    pts = []
    for k in range(n):
        a = 2 * math.pi * k / n
        s = math.sin(a)
        x = rx * math.cos(a) * (1 - 0.16 * max(s, 0) - 0.05 * s)
        y = ry * s
        c, si = math.cos(-tilt), math.sin(-tilt)
        pts.append((cx + x * c - y * si, cy + x * si + y * c))
    return pts


def _blade(x0, y0, x1, y1, width, blunt=0.55, n=24):
    """A leaf or toe from base (x0, y0) to tip (x1, y1): round at the base,
    pointed at the tip."""
    dx, dy = x1 - x0, y1 - y0
    length = math.hypot(dx, dy)
    ux, uy = dx / length, dy / length
    vx, vy = -uy, ux
    pts = []
    for k in range(n + 1):
        t = k / n
        half = width / 2 * math.sin(math.pi * t) ** blunt * (1 - 0.6 * t ** 2)
        pts.append((x0 + ux * length * t + vx * half, y0 + uy * length * t + vy * half))
    for k in range(n, -1, -1):
        t = k / n
        half = width / 2 * math.sin(math.pi * t) ** blunt * (1 - 0.6 * t ** 2)
        pts.append((x0 + ux * length * t - vx * half, y0 + uy * length * t - vy * half))
    return pts


PRINTS = [0x395e53, 0x974c30, 0x3a566d, 0x8b6231]
PRINT_SIZE = (0.72, 0.62)
PRINT_PLATE = (0.624, 0.528)
PRINT_FIELD = (0.596, 0.50)


def _paint_print(index):
    field = PRINTS[index]
    pl = Plate(*PRINT_PLATE, 0.014, *PRINT_FIELD)
    pl.field(field)
    if index == 0:
        # A three-toed footprint: a heel pad with three broad, splayed toes
        # ending in short claws, as a theropod leaves in mud.
        pl.poly(_egg(0, -0.095, 0.072, 0.066, 0.0), CREAM)
        pl.poly(_oval(0, -0.05, 0.058, 0.05), CREAM)
        for toe in (-1, 0, 1):
            ang = math.radians(90 - 36 * toe)
            bx, by = 0.012 * toe, -0.05
            length = 0.235 - 0.03 * abs(toe)
            tx, ty = bx + math.cos(ang) * length, by + math.sin(ang) * length
            pl.poly(_blade(bx, by, tx, ty, 0.074, blunt=0.25), CREAM)
    elif index == 1:
        # A bone: a shaft with knobbed ends.
        pl.rect(-0.17, -0.034, 0.17, 0.034, CREAM)
        pl.poly(_oval(0, 0, 0.16, 0.04), CREAM)
        for x in (-0.18, 0.18):
            for y in (-0.045, 0.045):
                pl.poly(_oval(x, y, 0.05, 0.055), CREAM)
            pl.poly(_oval(x - math.copysign(0.025, x), 0, 0.04, 0.05), CREAM)
    elif index == 2:
        # Two eggs, the golden one in front with a field-colored gap.
        pl.poly(_egg(-0.06, 0.01, 0.108, 0.158, -0.12), CREAM)
        pl.poly(_egg(0.112, -0.05, 0.09, 0.12, 0.26), field)
        pl.poly(_egg(0.112, -0.05, 0.077, 0.107, 0.26), 0xeeb85f)
    else:
        # A fern frond: a tapering, slightly curved stem with paired leaflets.
        def stem(t):
            return 0.018 * math.sin(math.pi * t), -0.215 + 0.43 * t
        pts_l, pts_r = [], []
        for k in range(21):
            t = k / 20
            x, y = stem(t)
            half = 0.009 * (1 - 0.75 * t)
            pts_l.append((x - half, y))
            pts_r.append((x + half, y))
        pl.poly(pts_l + pts_r[::-1], CREAM)
        pairs = 6
        for k in range(pairs):
            t = 0.12 + 0.78 * k / (pairs - 1)
            x, y = stem(t)
            size = 0.1 * (1 - 0.62 * k / (pairs - 1))
            for d in (-1, 1):
                ang = math.radians(90 - d * (58 - 10 * k / pairs))
                pl.poly(_blade(x, y, x + math.cos(ang) * size, y + math.sin(ang) * size, size * 0.52, blunt=0.6), CREAM)
        x, y = stem(1.0)
        pl.poly(_blade(x, y - 0.03, x + 0.004, y + 0.03, 0.03, blunt=0.6), CREAM)
    return pl.save(f"tunnel_print_{index}", index, 0.0022)


SIGN_SIZE = (0.96, 0.444)
SIGN_PLATE = (0.896, 0.394)
SIGN_FIELD = (0.866, 0.364)
SIGN_GREEN = 0x285043


def _paint_sign(kind):
    pl = Plate(*SIGN_PLATE, 0.015, *SIGN_FIELD)
    pl.field(SIGN_GREEN)
    # The arrow along +x on the right half.
    pl.rect(0.064, -0.035, 0.24, 0.035, CREAM)
    pl.poly([(0.235, -0.116), (0.39, 0.0), (0.235, 0.116)], CREAM)
    if kind == "dome":
        # The glass dome: a cream half disc with its pane ribs, on a gold
        # foundation band.
        cx, base = -0.21, -0.078
        rx, ry = 0.154, 0.168
        pl.poly([(cx + rx * math.cos(math.pi * k / 48), base + ry * math.sin(math.pi * k / 48)) for k in range(49)], CREAM)
        # Its frame drawn as a geodesic grid: meridians and two parallels.
        line = 0.0055 * pl.W / pl.w
        for lon in (-0.62, 0.0, 0.62):
            pts = [pl.p(cx + rx * math.sin(lon) * math.cos(math.pi / 2 * k / 20), base + ry * math.sin(math.pi / 2 * k / 20)) for k in range(21)]
            pl.d.line(pts, fill=_rgb(SIGN_GREEN), width=int(line), joint="curve")
        for lat in (0.42, 0.9):
            y = base + ry * math.sin(lat)
            half = rx * math.cos(lat)
            pl.d.line([pl.p(cx - half, y), pl.p(cx + half, y)], fill=_rgb(SIGN_GREEN), width=int(line))
        pl.rect(cx - 0.17, base - 0.031, cx + 0.17, base, 0xf3b943)
    else:
        # Daylight: a golden sun with eight cream rays.
        cx = -0.21
        pl.poly(_oval(cx, 0, 0.079, 0.079, n=48), 0xffd066)
        for i in range(8):
            a = i * math.pi / 4
            x, y = math.cos(a), math.sin(a)
            pl.poly([(cx + x * 0.164, y * 0.164), (cx + x * 0.098 - y * 0.026, y * 0.098 + x * 0.026),
                     (cx + x * 0.098 + y * 0.026, y * 0.098 - x * 0.026)], CREAM)
    return pl.save(f"tunnel_sign_{kind}", 10 + (kind == "exit"), 0.0012)


# ---------------------------------------------------------------- boards

def _stepped(name, mat, rings):
    """A closed solid stepping out of the wall: rings of (width, height, z)
    rectangles from the back outline to the front face, joined in order."""
    bm = bmesh.new()
    loops = []
    for w, h, z in rings:
        loops.append([bm.verts.new(kit.G(x, y, z)) for x, y in ((-w / 2, -h / 2), (w / 2, -h / 2), (w / 2, h / 2), (-w / 2, h / 2))])
    bm.faces.new(list(reversed(loops[0])))
    for a, b in zip(loops, loops[1:]):
        for k in range(4):
            bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
    bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return kit._object(name, bm, mat)


def _board_game(size, plate, field):
    w, h = size
    c = 0.006
    return [_stepped("board", kit.material("g", kit.flat(TIMBER)), [
        (w, h, 0.0), (w, h, FRAME_Z - c), (w - 2 * c, h - 2 * c, FRAME_Z),
        (plate[0], plate[1], FRAME_Z), (plate[0], plate[1], PLATE_Z),
        (field[0], field[1], PLATE_Z), (field[0], field[1], FIELD_Z)])]


def _board_hi(size, plate, field, path, seed):
    w, h = size
    rng = random.Random(seed)
    across = kit.material("frame_x", _timber_grain(0), 0.6)
    upright = kit.material("frame_y", _timber_grain(2), 0.6)
    enamel = kit.material("enamel", _decal(path, plate[0], plate[1]), 0.3)
    brass = kit.material("brass", _brass, 0.35)
    parts = []
    # The frame: rails across the top and bottom, stiles between them.
    rail = (h - plate[1]) / 2 + 0.02
    stile = (w - plate[0]) / 2 + 0.02
    for s in (-1, 1):
        b = kit.rounded_box(f"rail{s}", across, (0, s * (h - rail) / 2, FRAME_Z / 2), (w, rail, FRAME_Z), radius=0.005, segments=2)
        kit.displace(b, 0.0008, 0.05, levels=1)
        parts.append(b)
        b = kit.rounded_box(f"stile{s}", upright, (s * (w - stile) / 2, 0, FRAME_Z / 2 - 0.0004), (stile, h - 2 * rail + 0.002, FRAME_Z - 0.0008), radius=0.005, segments=2)
        kit.displace(b, 0.0008, 0.05, levels=1)
        parts.append(b)
    parts.append(kit.rounded_box("back", upright, (0, 0, FRAME_Z / 2 - 0.002), (w - 2 * stile + 0.01, h - 2 * rail + 0.01, FRAME_Z - 0.006), radius=0.0, segments=1))
    # The enamel plate and its raised field, edges rolled.
    parts.append(kit.rounded_box("plate", enamel, (0, 0, (FRAME_Z + PLATE_Z) / 2), (plate[0], plate[1], PLATE_Z - FRAME_Z + 0.001), radius=0.0025, segments=2))
    parts.append(kit.rounded_box("field", enamel, (0, 0, (PLATE_Z + FIELD_Z) / 2), (field[0], field[1], FIELD_Z - PLATE_Z + 0.001), radius=0.0025, segments=2))
    # Brass screw heads in the frame's corners, slots turned at random.
    sx = (w + plate[0]) / 4
    sy = (h + plate[1]) / 4
    for i, (x, y) in enumerate(((-sx, -sy), (sx, -sy), (sx, sy), (-sx, sy))):
        parts.append(kit.lathe(f"screw{i}", brass, [(0.0, 0.0065), (0.0018, 0.006), (0.0032, 0.0042), (0.0042, 0.0)], sides=14))
        ob = parts[-1]
        a = rng.uniform(0, math.pi)
        # The lathe runs along game x: turn it to point out of the wall (+z).
        ob.matrix_world = kit.Matrix.Translation(kit.G(x, y, FRAME_Z - 0.0005)) @ kit.Matrix.Rotation(a, 4, "Y") @ kit.Matrix.Rotation(math.pi / 2, 4, "Z")
        slot = kit.rounded_box(f"slot{i}", kit.material(f"slot{i}", kit.flat(0x4a3418), 0.8), (0, 0, 0), (0.011, 0.0012, 0.0016), radius=0.0, segments=1)
        slot.matrix_world = kit.Matrix.Translation(kit.G(x, y, FRAME_Z + 0.0036)) @ kit.Matrix.Rotation(a, 4, "Y")
        parts.append(slot)
    return parts


def tunnel_print(index):
    def build():
        return _board_hi(PRINT_SIZE, PRINT_PLATE, PRINT_FIELD, _paint_print(index), index)
    return build


def tunnel_print_game():
    return _board_game(PRINT_SIZE, PRINT_PLATE, PRINT_FIELD)


def tunnel_sign(kind):
    def build():
        return _board_hi(SIGN_SIZE, SIGN_PLATE, SIGN_FIELD, _paint_sign(kind), kind)
    return build


def tunnel_sign_game():
    return _board_game(SIGN_SIZE, SIGN_PLATE, SIGN_FIELD)


# ---------------------------------------------------------------- lantern

GLASS_Z = 0.045
CAP_Y = 0.114
CAP_Z = 0.055  # the caps reach back to the post face (z 0 to 0.11)


def _lit_glass(nodes, links, co):
    """Warm, lit glass: amber-cream, brightest in the middle, a faint frost."""
    n = noise(nodes, links, co, 12.0, 2.0)
    col = ramp(nodes, links, n, [(0.3, 0xffd685), (0.7, 0xffdf95)])
    y = math_node(nodes, links, "ABSOLUTE", kit.axis(nodes, links, co, 2))
    edge = math_node(nodes, links, "MULTIPLY_ADD", y, 9.0, -0.35, clamp=True)
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0xf0bd6a)]), math_node(nodes, links, "MULTIPLY", edge, 0.6))


def _lantern_parts(hi):
    iron = kit.material("iron", _iron_paint, 0.5)
    glass = kit.material("glass", _lit_glass, 0.15)
    r = 0.004 if hi else 0.0
    seg = 2 if hi else 1
    parts = [kit.rounded_box("glass", glass, (0, 0, GLASS_Z), (0.11, 0.2, 0.08), radius=0.003 if hi else 0.0, segments=seg)]
    for s in (-1, 1):
        parts.append(kit.rounded_box(f"cap{s}", iron, (0, s * CAP_Y, CAP_Z), (0.145, 0.029, 0.11), radius=r if hi else 0.004, segments=seg))
    # The hood: a low iron cone over the top cap, and a ring to lift it by.
    parts.append(kit.tube("hood", iron, (0, CAP_Y + 0.0145, CAP_Z), (0, CAP_Y + 0.042, CAP_Z), 0.054, 0.016, sides=12 if hi else 8))
    ring = shapes._torus("ring", iron, 0.017, 0.0035 if hi else 0.004, 14 if hi else 6, 6 if hi else 4)
    ring.matrix_world = kit.Matrix.Translation(kit.G(0, CAP_Y + 0.058, CAP_Z))
    parts.append(ring)
    # The backplate fixed to the post face, above and below the caps.
    parts.append(kit.rounded_box("back", iron, (0, 0, 0.0025), (0.05, 0.33, 0.005), radius=0.0015 if hi else 0.0, segments=1))
    if hi:
        # The guard wires over the glass, the post screws and a finial.
        for x in (-0.028, 0.028):
            parts.append(kit.tube(f"wire{x}", iron, (x, -0.1, GLASS_Z + 0.042), (x, 0.1, GLASS_Z + 0.042), 0.0028, 0.0028, sides=8))
        for s in (-1, 1):
            parts.append(kit.tube(f"side{s}", iron, (s * 0.057, -0.1, GLASS_Z), (s * 0.057, 0.1, GLASS_Z), 0.0028, 0.0028, sides=8))
            parts.append(kit.tube(f"post{s}", iron, (0, s * 0.155, 0.004), (0, s * 0.155, 0.009), 0.007, 0.006, sides=10))
        for s in (-1, 1):
            parts.append(kit.rounded_box(f"band{s}", iron, (0, s * 0.093, GLASS_Z), (0.116, 0.008, 0.086), radius=0.002, segments=1))
    return parts


def tunnel_lantern():
    return _lantern_parts(True)


def tunnel_lantern_game():
    return _lantern_parts(False)


# ---------------------------------------------------------------- ceiling light

def _diffuser(nodes, links, co):
    """Pale warm prismatic glass: faint ribs along z."""
    x = kit.axis(nodes, links, co, 0)
    rib = math_node(nodes, links, "SINE", math_node(nodes, links, "MULTIPLY", x, 300.0))
    rib = math_node(nodes, links, "MULTIPLY_ADD", rib, 0.5, 0.5)
    n = noise(nodes, links, co, 20.0, 3.0)
    col = ramp(nodes, links, n, [(0.3, 0xffeebd), (0.7, 0xfff3cb)])
    return mix(nodes, links, col, ramp(nodes, links, n, [(0.0, 0xf2dca8)]), math_node(nodes, links, "MULTIPLY", rib, 0.35))


def _light_parts(hi):
    iron = kit.material("iron", _iron_paint, 0.5)
    lens = kit.material("lens", _diffuser, 0.2)
    parts = [kit.rounded_box("housing", iron, (0, -0.035, 0), (0.43, 0.07, 0.36), radius=0.008 if hi else 0.008, segments=2 if hi else 1),
             kit.rounded_box("diffuser", lens, (0, -0.087, 0), (0.36, 0.045, 0.29), radius=0.006 if hi else 0.006, segments=2 if hi else 1)]
    # The wire guard: two bent rods across the diffuser, into the housing.
    sides = 8 if hi else 4
    y = -0.1145
    for x in (-0.09, 0.09):
        parts.append(kit.tube(f"guard{x}", iron, (x, y, -0.158), (x, y, 0.158), 0.0035, 0.0035, sides=sides))
        for s in (-1, 1):
            parts.append(kit.tube(f"leg{x}{s}", iron, (x, -0.064, s * 0.158), (x, y - 0.0035, s * 0.158), 0.0035, 0.0035, sides=sides, caps=hi))
    if hi:
        # Rivets along the housing's sides and a bezel lip round the lens.
        for s in (-1, 1):
            for k in range(5):
                x = -0.17 + 0.085 * k
                parts.append(kit.tube(f"rx{s}{k}", iron, (x, -0.035, s * 0.18), (x, -0.035, s * 0.1835), 0.005, 0.004, sides=8))
            for k in range(4):
                z = -0.12 + 0.08 * k
                parts.append(kit.tube(f"rz{s}{k}", iron, (s * 0.215, -0.035, z), (s * 0.2185, -0.035, z), 0.005, 0.004, sides=8))
        parts.append(kit.rounded_box("lip", iron, (0, -0.0705, 0), (0.374, 0.004, 0.304), radius=0.0015, segments=1))
    return parts


def tunnel_light():
    return _light_parts(True)


def tunnel_light_game():
    return _light_parts(False)


_BOARD = {"tris": 150, "sharp": 40, "ray": 0.006, "ao": 0.3, "ground": False, "roughness": 0.5, "view": (1.5, 15)}

shapes.PROPS.update({
    **{f"tunnel_print_{i}": {**_BOARD, "build": tunnel_print(i), "game": tunnel_print_game, "size": 256} for i in range(4)},
    "tunnel_sign_dome": {**_BOARD, "build": tunnel_sign("dome"), "game": tunnel_sign_game, "size": 512},
    "tunnel_sign_exit": {**_BOARD, "build": tunnel_sign("exit"), "game": tunnel_sign_game, "size": 512},
    "tunnel_lantern": {"build": tunnel_lantern, "game": tunnel_lantern_game, "tris": 200, "size": 256, "sharp": 45, "ray": 0.008, "ao": 0.25, "ground": False, "roughness": 0.4, "view": (1.6, 20)},
    "tunnel_light": {"build": tunnel_light, "game": tunnel_light_game, "tris": 150, "size": 256, "sharp": 45, "ray": 0.008, "ao": 0.25, "ground": False, "roughness": 0.45, "view": (1.6, 25)},
})
