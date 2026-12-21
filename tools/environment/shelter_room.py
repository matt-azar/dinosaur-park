#!/usr/bin/env python3
"""Write the Storm Shelter's walk-in room, assets/standalone/rooms/room_shelter.glb.

    python3 tools/environment/shelter_room.py [OUTPUT.glb]

The room follows the other room shells: one mesh, Y up, the door on the +Z
wall at x = 0, floor at y = 0, centered on the origin. Each vertex carries
UV0 at 0.5 per meter, UV1.x = the surface layer of godot/scripts/tex.gd and
an sRGB color. The matching layout (benches, places, lights) is `shelter` in
data/rooms.zig: keep the two in step when you move furniture.
"""
import json
import math
from pathlib import Path
import struct
import sys

W, D, H = 6.4, 5.6, 3.0  # Must equal width, depth, height in data/rooms.zig.
T = 0.05  # Wall thickness.

# Surface layers (godot/scripts/tex.gd).
PLAIN, WOOD, METAL, GLASS, PLASTER, CONCRETE, STRIPE = 0, 1, 4, 7, 8, 10, 6


def rgb(h):
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


WALL = rgb("d9d6c4")  # Pale civic cream, as the exterior trim.
LOWER = rgb("5f7f68")  # Painted green dado, the exterior's wall green.
FLOOR = rgb("9a978c")
CEIL = rgb("e8e4d6")
TRIM = rgb("eeeadb")
DOOR = rgb("1e4a48")  # The exterior's teal door.
BENCH = rgb("a8814a")
STEEL = rgb("6c7378")
DARK = rgb("33383b")
STORM = rgb("5d6f7c")  # Gray-blue sky through rain, on glass.
OUTSIDE = rgb("b9c6cc")  # The overcast sky seen from inside: glass reads dark here.
YELLOW = rgb("d7a52c")
RED = rgb("a8362c")
WHITE = rgb("f2efe6")
BLANKET = rgb("6e7f9a")
JUG = rgb("7fa6b8")

pos, nor, uv0, uv1, col, idx = [], [], [], [], [], []


def quad(p, n, layer, color):
    """p: four corners counterclockwise seen from the side n points to."""
    base = len(pos)
    ax = max(range(3), key=lambda i: abs(n[i]))
    a, b = [i for i in range(3) if i != ax]
    for v in p:
        pos.append(v)
        nor.append(n)
        uv0.append((v[a] * 0.5, v[b] * 0.5))
        uv1.append((float(layer), 0.0))
        col.append(color + (1.0,))
    idx.extend([base, base + 1, base + 2, base, base + 2, base + 3])


def box(x0, y0, z0, x1, y1, z1, layer, color, skip=()):
    """An axis-aligned box with outward faces. skip names faces left out."""
    faces = {
        "-x": ([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], (-1, 0, 0)),
        "+x": ([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], (1, 0, 0)),
        "-y": ([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], (0, -1, 0)),
        "+y": ([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], (0, 1, 0)),
        "-z": ([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], (0, 0, -1)),
        "+z": ([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1)),
    }
    for name, (p, n) in faces.items():
        if name not in skip:
            quad(p, n, layer, color)


def cylinder(cx, y0, cz, r, y1, layer, color, sides=10):
    for i in range(sides):
        a0, a1 = 2 * math.pi * i / sides, 2 * math.pi * (i + 1) / sides
        mid = (a0 + a1) / 2
        n = (math.sin(mid), 0, math.cos(mid))
        p0 = (cx + r * math.sin(a0), cz + r * math.cos(a0))
        p1 = (cx + r * math.sin(a1), cz + r * math.cos(a1))
        base = len(pos)
        for (x, z), y in ((p0, y0), (p1, y0), (p1, y1), (p0, y1)):
            pos.append((x, y, z))
            nor.append(n)
            uv0.append((math.atan2(x - cx, z - cz) * r * 0.5, y * 0.5))
            uv1.append((float(layer), 0.0))
            col.append(color + (1.0,))
        idx.extend([base, base + 1, base + 2, base, base + 2, base + 3])
        base = len(pos)
        for x, z in ((cx, cz), p0, p1):
            pos.append((x, y1, z))
            nor.append((0, 1, 0))
            uv0.append((x * 0.5, z * 0.5))
            uv1.append((float(layer), 0.0))
            col.append(color + (1.0,))
        idx.extend([base, base + 1, base + 2])


hw, hd = W / 2, D / 2

# Shell: floor, ceiling and four walls facing in.
box(-hw - T, -0.1, -hd - T, hw + T, 0, hd + T, CONCRETE, FLOOR, skip=("-y",))
box(-hw - T, H, -hd - T, hw + T, H + 0.1, hd + T, PLASTER, CEIL, skip=("+y",))
for sx in (-1, 1):
    x = sx * hw
    box(min(x, x + sx * T), 0, -hd, max(x, x + sx * T), H, hd, PLASTER, WALL)
for sz in (-1, 1):
    z = sz * hd
    box(-hw, 0, min(z, z + sz * T), hw, H, max(z, z + sz * T), PLASTER, WALL)

# Green dado to 1.1 m with a cream rail, broken by the door.
DADO, RAIL = 1.1, 0.04


def dado_x(x, z0, z1, outward):
    a, b = (x - outward * 0.015, x) if outward > 0 else (x, x - outward * 0.015)
    box(min(a, b), 0, z0, max(a, b), DADO, z1, PLASTER, LOWER)
    box(min(a, b) - 0.01, DADO, z0, max(a, b) + 0.01, DADO + RAIL, z1, PLAIN, TRIM)


def dado_z(z, x0, x1, outward):
    a, b = (z - outward * 0.015, z) if outward > 0 else (z, z - outward * 0.015)
    box(x0, 0, min(a, b), x1, DADO, max(a, b), PLASTER, LOWER)
    box(x0, DADO, min(a, b) - 0.01, x1, DADO + RAIL, max(a, b) + 0.01, PLAIN, TRIM)


dado_x(-hw, -hd, hd, -1)
dado_x(hw, -hd, hd, 1)
dado_z(-hd, -hw, hw, -1)
dado_z(hd, -hw, -0.66, 1)
dado_z(hd, 0.66, hw, 1)

# Skirting.
for sx in (-1, 1):
    x = sx * (hw - 0.02)
    box(x - 0.02, 0, -hd, x + 0.02, 0.1, hd, PLAIN, DARK)

# Door on the +Z wall: frame, teal leaf, push bar, small wired window.
z = hd
box(-0.66, 0, z - 0.06, -0.56, 2.25, z, PLAIN, TRIM)
box(0.56, 0, z - 0.06, 0.66, 2.25, z, PLAIN, TRIM)
box(-0.66, 2.15, z - 0.06, 0.66, 2.25, z, PLAIN, TRIM)
box(-0.56, 0, z - 0.04, 0.56, 2.15, z, PLAIN, DOOR)
box(-0.42, 1.0, z - 0.11, 0.42, 1.06, z - 0.04, METAL, STEEL)
box(-0.2, 1.45, z - 0.045, 0.2, 1.9, z - 0.04, GLASS, STORM)
# A "SHELTER" sign stripe above the door: yellow and black hazard band.
box(-0.9, 2.4, z - 0.03, 0.9, 2.6, z, STRIPE, YELLOW)

# Windows, two on each side wall, with storm shutters half closed.
for sx in (-1, 1):
    x = sx * hw
    inward = -sx
    for wz in (-1.2, 0.9):
        z0, z1 = wz - 0.55, wz + 0.55
        face = x + inward * 0.01
        box(min(face, x), 1.45, z0, max(face, x), 2.35, z1, PLAIN, OUTSIDE)
        # Frame.
        for a, b, y0, y1 in ((z0 - 0.06, z0, 1.39, 2.41), (z1, z1 + 0.06, 1.39, 2.41),
                             (z0, z1, 1.39, 1.45), (z0, z1, 2.35, 2.41)):
            f = x + inward * 0.05
            box(min(f, x), y0, a, max(f, x), y1, b, PLAIN, TRIM)
        # Muntin.
        f = x + inward * 0.03
        box(min(f, x), 1.45, wz - 0.02, max(f, x), 2.35, wz + 0.02, PLAIN, TRIM)
        # Sill.
        f = x + inward * 0.12
        box(min(f, x), 1.36, z0 - 0.08, max(f, x), 1.39, z1 + 0.08, WOOD, BENCH)

# Benches along both side walls: slatted seat, back rail, steel legs.
BZ0, BZ1 = -1.95, 1.35
for sx in (-1, 1):
    wall = sx * hw
    inner = wall - sx * 0.48
    x0, x1 = min(wall, inner), max(wall, inner)
    for i in range(4):
        a = x0 + (x1 - x0) * i / 4
        box(a + 0.008, 0.42, BZ0, a + (x1 - x0) / 4 - 0.008, 0.46, BZ1, WOOD, BENCH)
    box(x0, 0.38, BZ0, x1, 0.42, BZ1, METAL, STEEL, skip=("+y",))
    for lz in (BZ0 + 0.1, (BZ0 + BZ1) / 2, BZ1 - 0.1):
        lx = inner + sx * 0.05
        box(min(lx, lx + sx * 0.04), 0, lz - 0.02, max(lx, lx + sx * 0.04), 0.38, lz + 0.02, METAL, DARK)
    for ry in (0.62, 0.82):
        r0 = wall - sx * 0.06
        box(min(wall, r0), ry, BZ0, max(wall, r0), ry + 0.1, BZ1, WOOD, BENCH)

# Back wall: steel shelving with water jugs, blankets, a first aid box and a radio.
SX0, SX1, SZ0, SZ1 = -1.5, 1.5, -hd, -hd + 0.42
for y in (0.12, 0.62, 1.12, 1.62):
    box(SX0, y, SZ0, SX1, y + 0.03, SZ1, METAL, STEEL)
for px in (SX0, SX1 - 0.04):
    for pz in (SZ0, SZ1 - 0.04):
        box(px, 0, pz, px + 0.04, 1.75, pz + 0.04, METAL, DARK)
for i, jx in enumerate((-1.3, -1.0, -0.7, -0.4)):
    cylinder(jx, 0.15, SZ0 + 0.2, 0.12, 0.55, PLAIN, JUG)
    cylinder(jx, 0.55, SZ0 + 0.2, 0.03, 0.6, PLAIN, WHITE)
for i, bx in enumerate((0.0, 0.42, 0.84)):
    for k in range(3):
        c = BLANKET if (i + k) % 2 else rgb("8a6a58")
        box(bx, 0.15 + k * 0.1, SZ0 + 0.04, bx + 0.38, 0.24 + k * 0.1, SZ1 - 0.04, PLAIN, c)
box(-1.35, 0.65, SZ0 + 0.06, -0.85, 0.95, SZ1 - 0.06, PLAIN, WHITE)
box(-1.14, 0.75, SZ1 - 0.061, -1.06, 0.85, SZ1 - 0.06, PLAIN, RED)
box(-1.18, 0.79, SZ1 - 0.061, -1.02, 0.81, SZ1 - 0.06, PLAIN, RED)
box(-0.6, 0.65, SZ0 + 0.1, 0.0, 0.9, SZ1 - 0.08, PLAIN, DARK)
box(-0.55, 0.7, SZ1 - 0.081, -0.25, 0.85, SZ1 - 0.08, METAL, STEEL)
cylinder(-0.12, 0.72, SZ1 - 0.09, 0.05, 0.76, PLAIN, rgb("c9c4b4"))
box(-0.08, 0.9, SZ0 + 0.25, -0.06, 1.1, SZ0 + 0.27, METAL, DARK)  # Antenna.
for k, fx in enumerate((0.2, 0.55, 0.9)):
    box(fx, 0.65, SZ0 + 0.08, fx + 0.3, 0.95, SZ1 - 0.08, PLAIN, rgb("b9a77e"))  # Ration boxes.
    box(fx, 1.15, SZ0 + 0.08, fx + 0.3, 1.4, SZ1 - 0.08, PLAIN, rgb("b9a77e") if k != 1 else YELLOW)
for k, lx in enumerate((-1.3, -0.95, -0.6)):  # Lanterns.
    cylinder(lx, 1.15, SZ0 + 0.2, 0.08, 1.38, METAL, rgb("c24a2a"))
    cylinder(lx, 1.38, SZ0 + 0.2, 0.03, 1.45, METAL, DARK)

# Fire extinguisher by the door and a rain poncho rail on the other side.
cylinder(1.05, 0.35, hd - 0.12, 0.08, 0.85, METAL, RED)
cylinder(1.05, 0.85, hd - 0.12, 0.03, 0.92, METAL, DARK)
box(-1.75, 1.7, hd - 0.06, -0.95, 1.74, hd, WOOD, BENCH)
for k, px in enumerate((-1.6, -1.35, -1.1)):
    c = YELLOW if k != 1 else rgb("c2552b")
    box(px - 0.1, 0.95, hd - 0.1, px + 0.1, 1.7, hd - 0.03, PLAIN, c)

# Ceiling: a cupola well lets in gray light, two pendant lamps.
box(-0.7, H - 0.02, -0.7, 0.7, H, 0.7, GLASS, rgb("8d9ca6"))
for lz in (-1.1, 0.9):
    cylinder(0, H - 0.45, lz, 0.01, H, METAL, DARK, sides=6)
    cylinder(0, H - 0.6, lz, 0.22, H - 0.45, METAL, rgb("4c6656"))
    cylinder(0, H - 0.64, lz, 0.1, H - 0.6, PLAIN, rgb("fff3d0"), sides=8)

# Floor: painted keep-clear line in front of the door.
box(-0.8, 0, hd - 1.05, 0.8, 0.003, hd - 1.0, STRIPE, YELLOW)


def write(path):
    def pack(fmt, rows):
        return b"".join(struct.pack("<" + fmt, *r) for r in rows)

    arrays = [
        (pack("3f", pos), 34962, "VEC3", 5126, len(pos)),
        (pack("3f", nor), 34962, "VEC3", 5126, len(nor)),
        (pack("2f", uv0), 34962, "VEC2", 5126, len(uv0)),
        (pack("2f", uv1), 34962, "VEC2", 5126, len(uv1)),
        (pack("4f", col), 34962, "VEC4", 5126, len(col)),
        (struct.pack(f"<{len(idx)}I", *idx), 34963, "SCALAR", 5125, len(idx)),
    ]
    blob, views, accessors = b"", [], []
    for data, target, kind, comp, count in arrays:
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data), "target": target})
        acc = {"bufferView": len(views) - 1, "componentType": comp, "count": count, "type": kind}
        if kind == "VEC3" and not accessors:
            acc["min"] = [min(v[i] for v in pos) for i in range(3)]
            acc["max"] = [max(v[i] for v in pos) for i in range(3)]
        accessors.append(acc)
        blob += data
        blob += b"\0" * (-len(blob) % 4)
    doc = {
        "asset": {"generator": "Dinosaur Park", "version": "2.0"},
        "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}],
        "meshes": [{"name": "room_shelter", "primitives": [{
            "attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2, "TEXCOORD_1": 3, "COLOR_0": 4},
            "indices": 5, "material": 0, "mode": 4}]}],
        "materials": [{"pbrMetallicRoughness": {"baseColorFactor": [1.0, 1.0, 1.0, 1.0],
                                                "metallicFactor": 0.0, "roughnessFactor": 0.85}}],
        "accessors": accessors, "bufferViews": views, "buffers": [{"byteLength": len(blob)}],
    }
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    out = struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(text) + 8 + len(blob))
    out += struct.pack("<I4s", len(text), b"JSON") + text
    out += struct.pack("<I4s", len(blob), b"BIN\0") + blob
    Path(path).write_bytes(out)
    print(f"{path}: {len(pos)} vertices, {len(idx) // 3} triangles")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[2]
    write(sys.argv[1] if len(sys.argv) > 1 else root / "assets/standalone/rooms/room_shelter.glb")
