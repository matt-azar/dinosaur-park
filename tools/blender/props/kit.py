"""Blender helpers for the prop builder: shapes, paint, reduction, baking.

Shapes are written in game coordinates (x right, y up, z forward, meters) and
placed in Blender as (x, -z, y), as tools/blender/lib.py does.
"""

import math
import random

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector


def G(x, y, z):
    return Vector((x, -z, y))


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 1
    sc.cycles.use_denoising = False


# ---------------------------------------------------------------- shapes

def _object(name, bm, material):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.append(material)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def blob(name, material, center, size, yaw=0.0, rough=0.12, subdiv=3, seed=None, squash=None, facets=0):
    """A rounded lump (stone, fruit body): a subdivided cube pushed onto an
    ellipsoid, then roughened. size = full extents in game meters."""
    rng = random.Random(seed if seed is not None else name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=subdiv, use_grid_fill=True)
    ph = [rng.uniform(0, 6.28) for _ in range(6)]
    for v in bm.verts:
        d = v.co.normalized()
        g = Vector((d.x, d.z, -d.y))  # the direction in game axes
        # Lumps: a few low-frequency waves over the direction.
        w = (math.sin(g.x * 2.1 + ph[0]) * math.sin(g.y * 1.7 + ph[1]) + math.sin(g.z * 2.4 + ph[2]) * 0.6
             + 0.4 * math.sin(g.x * 4.3 + g.z * 3.1 + ph[3]))
        r = 1.0 + rough * w
        if squash:
            r *= squash(g)
        v.co = d * r
    # Chiseled faces: clamp the lump against a few random planes.
    for _ in range(facets):
        n = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1) * 0.6)).normalized()
        off = rng.uniform(0.62, 0.86)
        for v in bm.verts:
            k = v.co.dot(n)
            if k > off:
                v.co -= n * (k - off)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0] / 2, v.co.y * size[2] / 2, v.co.z * size[1] / 2))
    ob = _object(name, bm, material)
    ob.matrix_world = Matrix.Translation(G(*center)) @ Matrix.Rotation(yaw, 4, "Z")
    return ob


def settle(ob):
    """Moves an object's placement into its vertices, so paint that reads
    object-space coordinates (radial, axis) sees the prop's own frame."""
    ob.data.transform(ob.matrix_world)
    ob.matrix_world = Matrix.Identity(4)
    return ob


def rounded_box(name, material, center, size, radius=0.03, yaw=0.0, segments=2, sag=0.0):
    """A soft box (a pack body, a strap). sag pulls the top's middle down."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[2], v.co.z * size[1]))
    if radius > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(radius, min(size) * 0.45), segments=segments, affect="EDGES", profile=0.5)
    if sag:
        for v in bm.verts:
            if v.co.z > 0:
                v.co.z -= sag * (1 - (2 * v.co.x / size[0]) ** 2) * (1 - (2 * v.co.y / size[2]) ** 2)
    ob = _object(name, bm, material)
    ob.matrix_world = Matrix.Translation(G(*center)) @ Matrix.Rotation(yaw, 4, "Z")
    return ob


def tube(name, material, a, b, ra, rb, sides=8, rings=1, bend=None, caps=True):
    """A tapered cylinder from game point a to b. bend(t) -> game offset."""
    A, B = G(*a), G(*b)
    axis = (B - A)
    length = axis.length
    z = axis.normalized()
    u = z.cross(Vector((0, 0, 1)) if abs(z.z) < 0.9 else Vector((1, 0, 0))).normalized()
    w = z.cross(u)
    bm = bmesh.new()
    loops = []
    for r in range(rings + 1):
        t = r / rings
        c = A + axis * t
        if bend:
            c = c + G(*bend(t))
        rad = ra + (rb - ra) * t
        ring = []
        for s in range(sides):
            ang = 2 * math.pi * s / sides
            ring.append(bm.verts.new(c + (u * math.cos(ang) + w * math.sin(ang)) * rad))
        loops.append(ring)
    for r in range(rings):
        for s in range(sides):
            s2 = (s + 1) % sides
            bm.faces.new((loops[r][s], loops[r][s2], loops[r + 1][s2], loops[r + 1][s]))
    if caps:
        bm.faces.new(list(reversed(loops[0])))
        bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return _object(name, bm, material)


def lathe(name, material, profile, sides=32):
    """A solid of revolution about the game X axis (a tire, a rim). profile:
    (x, radius) pairs in order; a radius of 0 closes that end."""
    bm = bmesh.new()
    rings = []
    for x, r in profile:
        if r <= 0:
            rings.append([bm.verts.new(G(x, 0, 0))])
            continue
        rings.append([bm.verts.new(G(x, r * math.cos(2 * math.pi * s / sides), r * math.sin(2 * math.pi * s / sides)))
                      for s in range(sides)])
    for a, b in zip(rings, rings[1:]):
        for s in range(sides):
            if len(a) == 1:
                bm.faces.new((a[0], b[(s + 1) % sides], b[s]))
            elif len(b) == 1:
                bm.faces.new((a[s], a[(s + 1) % sides], b[0]))
            else:
                bm.faces.new((a[s], a[(s + 1) % sides], b[(s + 1) % sides], b[s]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return _object(name, bm, material)


def sheet(name, material, points, width, thick=0.004):
    """A leaf: a strip along game points with a width profile, given
    thickness so it shows from both sides with one-sided materials."""
    bm = bmesh.new()
    rows = []
    n = len(points)
    for i, p in enumerate(points):
        t = i / (n - 1)
        half = width * math.sin(math.pi * min(max(t, 0.04), 0.96)) * 0.5
        P = G(*p)
        nxt = G(*points[min(i + 1, n - 1)]) - G(*points[max(i - 1, 0)])
        side = nxt.cross(Vector((0, 0, 1))).normalized()
        mid = bm.verts.new(P + Vector((0, 0, half * 0.25)))
        rows.append((bm.verts.new(P - side * half), mid, bm.verts.new(P + side * half)))
    for i in range(n - 1):
        a, b = rows[i], rows[i + 1]
        bm.faces.new((a[0], a[1], b[1], b[0]))
        bm.faces.new((a[1], a[2], b[2], b[1]))
    ob = _object(name, bm, material)
    mod = ob.modifiers.new("solid", "SOLIDIFY")
    mod.thickness = thick
    mod.offset = 0
    return ob


def displace(ob, strength, scale, detail=6.0, levels=2):
    """Fine surface detail for the normal bake (high model only)."""
    sub = ob.modifiers.new("sub", "SUBSURF")
    sub.levels = levels
    sub.render_levels = levels
    tex = bpy.data.textures.new(ob.name + "_d", "CLOUDS")
    tex.noise_scale = scale
    tex.noise_depth = int(detail)
    d = ob.modifiers.new("disp", "DISPLACE")
    d.texture = tex
    d.strength = strength
    d.mid_level = 0.5
    d.texture_coords = "GLOBAL"


# ---------------------------------------------------------------- paint

def material(name, build, roughness=0.8):
    """A material whose base color is made by build(nodes, links, coord)
    returning a color socket. coord is the object-space position (game
    meters, Blender axes)."""
    m = bpy.data.materials.new(name)
    nt = m.node_tree
    nodes, links = nt.nodes, nt.links
    for n in list(nodes):
        nodes.remove(n)
    out = nodes.new("ShaderNodeOutputMaterial")
    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = roughness
    links.new(bsdf.outputs[0], out.inputs[0])
    tc = nodes.new("ShaderNodeTexCoord")
    col = build(nodes, links, tc.outputs["Object"])
    links.new(col, bsdf.inputs["Base Color"])
    return m


def noise(nodes, links, coord, scale, detail=4.0, rough=0.55, distortion=0.0):
    n = nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = rough
    n.inputs["Distortion"].default_value = distortion
    links.new(coord, n.inputs["Vector"])
    return n.outputs["Fac"]


def ramp(nodes, links, fac, stops):
    """stops: [(position, hex color)]."""
    r = nodes.new("ShaderNodeValToRGB")
    cr = r.color_ramp
    while len(cr.elements) > 1:
        cr.elements.remove(cr.elements[-1])
    for i, (pos, hx) in enumerate(stops):
        e = cr.elements[0] if i == 0 else cr.elements.new(pos)
        e.position = pos
        e.color = (*srgb(hx), 1.0)
    links.new(fac, r.inputs["Fac"])
    return r.outputs["Color"]


def mix(nodes, links, a, b, fac, blend="MIX"):
    m = nodes.new("ShaderNodeMix")
    m.data_type = "RGBA"
    m.blend_type = blend
    if isinstance(fac, float):
        m.inputs["Factor"].default_value = fac
    else:
        links.new(fac, m.inputs["Factor"])
    links.new(a, m.inputs[6])
    links.new(b, m.inputs[7])
    return m.outputs[2]


def math_node(nodes, links, op, a, b=None, c=None, clamp=False):
    m = nodes.new("ShaderNodeMath")
    m.operation = op
    m.use_clamp = clamp
    for i, x in enumerate((a, b, c)):
        if x is None:
            continue
        if isinstance(x, (int, float)):
            m.inputs[i].default_value = x
        else:
            links.new(x, m.inputs[i])
    return m.outputs[0]


def axis(nodes, links, coord, which):
    """One component of a vector socket (0 x, 1 y, 2 z, Blender axes)."""
    s = nodes.new("ShaderNodeSeparateXYZ")
    links.new(coord, s.inputs[0])
    return s.outputs[which]


def radial(nodes, links, coord):
    """Horizontal distance from the origin (game x/z)."""
    s = nodes.new("ShaderNodeSeparateXYZ")
    links.new(coord, s.inputs[0])
    c = nodes.new("ShaderNodeCombineXYZ")
    links.new(s.outputs[0], c.inputs[0])
    links.new(s.outputs[1], c.inputs[1])
    ln = nodes.new("ShaderNodeVectorMath")
    ln.operation = "LENGTH"
    links.new(c.outputs[0], ln.inputs[0])
    return ln.outputs["Value"]


def srgb(hx):
    def lin(c):
        c /= 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return (lin((hx >> 16) & 255), lin((hx >> 8) & 255), lin(hx & 255))


def flat(hx):
    return lambda nodes, links, coord: ramp(nodes, links, noise(nodes, links, coord, 1), [(0, hx)])


# ---------------------------------------------------------------- reduce

def _select_only(obs):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]


def join(parts):
    """Joins game parts (their modifiers applied) into one object."""
    _select_only(parts)
    for c in parts:
        bpy.context.view_layer.objects.active = c
        for m in list(c.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
    _select_only(parts)
    if len(parts) > 1:
        bpy.ops.object.join()
    return bpy.context.view_layer.objects.active


def game_mesh(hi, tris, sharp=40):
    """Copies the detailed parts without their detail modifiers, joins and
    reduces them to about `tris` triangles, splits hard edges by angle and
    unwraps. Returns the game object; `hi` stays for baking."""
    copies = []
    for ob in hi:
        c = ob.copy()
        c.data = ob.data.copy()
        for m in list(c.modifiers):
            if m.type in ("DISPLACE", "SUBSURF"):
                c.modifiers.remove(m)
        bpy.context.scene.collection.objects.link(c)
        copies.append(c)
    _select_only(copies)
    for c in copies:
        bpy.context.view_layer.objects.active = c
        for m in list(c.modifiers):
            bpy.ops.object.modifier_apply(modifier=m.name)
    _select_only(copies)
    bpy.ops.object.join()
    lo = bpy.context.view_layer.objects.active
    return finish(lo, tris, sharp)


def finish(lo, tris, sharp=40):
    """Reduces one joined game object to about `tris` triangles, splits hard
    edges and unwraps it. A builder that models its own game mesh (spec
    "game") passes it here directly."""
    _select_only([lo])
    lo.name = "game"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    now = sum(len(p.vertices) - 2 for p in lo.data.polygons)
    if now > tris:
        d = lo.modifiers.new("dec", "DECIMATE")
        d.ratio = tris / now
        d.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier="dec")
    bm = bmesh.new()
    bm.from_mesh(lo.data)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(lo.data)
    bm.free()
    for p in lo.data.polygons:
        p.use_smooth = True
    lo.data.set_sharp_from_angle(angle=math.radians(sharp))
    # Only the game mesh is unwrapped. Keep the high parts' materials.
    _select_only([lo])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.01, area_weight=0.0, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(margin=0.008, rotate=True)
    bpy.ops.object.mode_set(mode="OBJECT")
    return lo


# ---------------------------------------------------------------- bake

def _image(name, size, data=False):
    img = bpy.data.images.new(name, size, size, alpha=False, float_buffer=data)
    if data:
        img.colorspace_settings.name = "Non-Color"
    return img


def _pixels(img):
    a = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(img.size[1], img.size[0], 4)[::-1]


def bake(lo, hi, size, ground=True, ao=0.55, ray=0.02):
    """Bakes color (times a share of occlusion) and a tangent normal map from
    the detailed parts onto the game mesh. Returns uint8 arrays (H, W, 3)."""
    sc = bpy.context.scene
    lo_mat = bpy.data.materials.new("bake_target")
    lo.data.materials.clear()
    lo.data.materials.append(lo_mat)
    plane = None
    if ground:
        bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, -0.002))
        plane = bpy.context.view_layer.objects.active
        plane.data.materials.append(material("ground", flat(0x777777)))
    # The detailed parts are baked "selected to active" onto the game mesh.
    mats = [m for m in bpy.data.materials if m.use_nodes or True]
    out = {}
    for kind, data in (("DIFFUSE", True), ("NORMAL", True), ("AO", True)):
        img = _image(kind, size, data)
        node = lo_mat.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = img
        lo_mat.node_tree.nodes.active = node
        _select_only([lo] + hi)
        for h in hi:
            h.select_set(True)
        lo.select_set(True)
        bpy.context.view_layer.objects.active = lo
        b = sc.render.bake
        b.margin = 8
        b.margin_type = "EXTEND"
        b.use_selected_to_active = True
        b.cage_extrusion = ray
        b.max_ray_distance = ray * 3
        sc.cycles.samples = 24 if kind == "AO" else 1
        if kind == "DIFFUSE":
            b.use_pass_direct = False
            b.use_pass_indirect = False
            b.use_pass_color = True
        if kind == "AO":
            # Occlusion from the game mesh itself and the ground, not the
            # high parts (which would hide under each other).
            b.use_selected_to_active = False
            _select_only([lo])
            for h in hi:
                h.hide_render = True
            sc.world = sc.world or bpy.data.worlds.new("w")
            sc.world.light_settings.distance = 0.25
            bpy.ops.object.bake(type="AO", use_selected_to_active=False, margin=8)
            for h in hi:
                h.hide_render = False
        else:
            bpy.ops.object.bake(type=kind, use_selected_to_active=True, cage_extrusion=ray,
                                max_ray_distance=ray * 3, margin=8,
                                pass_filter={"COLOR"} if kind == "DIFFUSE" else set())
        out[kind] = _pixels(img)[..., :3]
        lo_mat.node_tree.nodes.remove(node)
    if plane:
        bpy.data.objects.remove(plane)
    col = out["DIFFUSE"]
    # sRGB encode the linear baked color, with a share of the occlusion.
    occ = np.clip(out["AO"][..., :1], 0, 1)
    col = col * (1 - ao + ao * occ)
    col = np.where(col <= 0.0031308, col * 12.92, 1.055 * np.power(np.clip(col, 0, 1), 1 / 2.4) - 0.055)
    color = (np.clip(col, 0, 1) * 255 + 0.5).astype(np.uint8)
    normal = (np.clip(out["NORMAL"], 0, 1) * 255 + 0.5).astype(np.uint8)
    return color, normal


# ---------------------------------------------------------------- preview

def preview(lo, color_png, normal_png, out_png, view):
    """A picture of the game mesh with its baked maps under a sun."""
    sc = bpy.context.scene
    m = bpy.data.materials.new("preview")
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(color_png)
    nt.links.new(t.outputs[0], bsdf.inputs["Base Color"])
    n = nt.nodes.new("ShaderNodeTexImage")
    n.image = bpy.data.images.load(normal_png)
    n.image.colorspace_settings.name = "Non-Color"
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(n.outputs[0], nm.inputs["Color"])
    nt.links.new(nm.outputs[0], bsdf.inputs["Normal"])
    lo.data.materials.clear()
    lo.data.materials.append(m)
    for o in list(bpy.data.objects):
        if o != lo:
            bpy.data.objects.remove(o)
    floor_z = min(c.z for c in [lo.matrix_world @ Vector(c) for c in lo.bound_box])
    bpy.ops.mesh.primitive_plane_add(size=30, location=(0, 0, floor_z - 0.001))
    bpy.context.view_layer.objects.active.data.materials.append(material("g", flat(0x6d8f45)))
    lo.hide_render = False
    dist, elev = view
    bb = [lo.matrix_world @ Vector(c) for c in lo.bound_box]
    center = sum(bb, Vector()) / 8
    radius = max((c - center).length for c in bb)
    d = radius * 2.6 * dist
    e = math.radians(elev)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("cam", cam_data)
    sc.collection.objects.link(cam)
    cam.location = center + Vector((d * math.cos(e) * 0.6, -d * math.cos(e) * 0.8, d * math.sin(e)))
    cam.rotation_euler = (center - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(40), math.radians(15), math.radians(-30))
    sc.collection.objects.link(sun)
    sc.world = bpy.data.worlds.new("w")
    sc.world.color = (0.35, 0.4, 0.5)
    sc.render.resolution_x = 640
    sc.render.resolution_y = 480
    sc.cycles.samples = 24
    sc.render.filepath = out_png
    bpy.ops.render.render(write_still=True)
