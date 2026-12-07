"""Shared helpers for building the game's creature models in Blender.

Shapes are written in game coordinates (x: right, y: up, z: forward, metres,
feet at y = 0) and converted to Blender's (x, -z, y) here, so the exported
glTF faces +Z in Godot.

A model is built in groups of closed shapes:
  * fused groups ("body", "jaw"): every shape in the group is voxel-remeshed
    into one smooth sculpt (the high-detail mesh), from which a clean quad
    game mesh is made and baked;
  * "hard" parts (teeth, eyes, claws, horns...): kept as modelled, each face
    tagged with a material id, each part tied to one bone.
"""

import math

import addon_utils
import bpy
import numpy as np
from mathutils import Matrix, Vector

# Material ids (baked into an id map, used by the painters).
M_HIDE, M_JAW, M_TOOTH, M_CLAW, M_HORN, M_DARK, M_EYE, M_PUPIL, M_TONGUE, M_NOSTRIL, M_FEATHER, M_PLATE = range(12)
N_MATS = 12


def G(x, y, z):
    """Game coordinates to Blender coordinates."""
    return Vector((x, -z, y))


def v3(p):
    return Vector((float(p[0]), float(p[1]), float(p[2])))


# --- Shape making (game coordinates) ----------------------------------------

def catmull(rings, steps):
    """Smooths a list of rings [centre, w, up, down, power, top] (Catmull-Rom
    through the centres, eased sizes)."""
    rings = [_full(r) for r in rings]
    if steps <= 1 or len(rings) < 2:
        return rings
    out = []
    n = len(rings)
    for i in range(n - 1):
        p0, p1, p2, p3 = (rings[max(i - 1, 0)][0], rings[i][0], rings[i + 1][0], rings[min(i + 2, n - 1)][0])
        a, b = rings[i], rings[i + 1]
        for s in range(steps):
            t = s / steps
            t2, t3 = t * t, t * t * t
            p = 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
            e = t * t * (3 - 2 * t)
            out.append([p] + [a[k] + (b[k] - a[k]) * e for k in range(1, 6)])
    out.append(rings[-1])
    return out


def _full(r):
    c = v3(r[0])
    w = float(r[1])
    up = float(r[2])
    down = float(r[3]) if len(r) > 3 else up
    pw = float(r[4]) if len(r) > 4 else 2.0
    top = float(r[5]) if len(r) > 5 else 1.0
    return [c, w, up, down, pw, top]


def loft(rings, segs=16, caps=True):
    """A closed tube through rings [centre, half_width, half_up, half_down,
    power, top]. top scales the width towards the upper edge (below 1 gives
    a section narrow on top with steep sides, like a skull). Width lies along +X (or forward for tubes along X); "up" is the
    other way across. Rings of near-zero size become a single point.
    Returns (verts, faces) in game coordinates."""
    rings = [_full(r) for r in rings]
    n = len(rings)
    verts, faces, rows = [], [], []
    for i, r in enumerate(rings):
        c, w, h, hd, pw, top = r
        prev = rings[max(i - 1, 0)][0]
        nxt = rings[min(i + 1, n - 1)][0]
        t = nxt - prev
        t = t.normalized() if t.length > 1e-6 else Vector((0, 0, 1))
        side = Vector((1, 0, 0))
        if abs(t.dot(side)) > 0.9:
            side = Vector((0, 0, -1))
        up = t.cross(side).normalized()
        side = up.cross(t).normalized()
        if max(w, h, hd) < 1e-4:
            rows.append([len(verts)])
            verts.append(c.copy())
            continue
        e = 2.0 / pw
        row = []
        for j in range(segs):
            a = math.tau * j / segs - math.pi * 0.5
            ca, sa = math.cos(a), math.sin(a)
            x = math.copysign(abs(ca) ** e, ca) * w
            y = math.copysign(abs(sa) ** e, sa) * (h if sa >= 0 else hd)
            if sa > 0:
                x *= 1.0 + (top - 1.0) * abs(sa) ** e
            row.append(len(verts))
            verts.append(c + side * x + up * y)
        rows.append(row)
    for i in range(n - 1):
        a, b = rows[i], rows[i + 1]
        if len(a) == 1 and len(b) == 1:
            continue
        if len(a) == 1:
            for j in range(segs):
                faces.append((a[0], b[(j + 1) % segs], b[j]))
        elif len(b) == 1:
            for j in range(segs):
                faces.append((a[j], a[(j + 1) % segs], b[0]))
        else:
            for j in range(segs):
                faces.append((a[j], a[(j + 1) % segs], b[(j + 1) % segs], b[j]))
    if caps:
        if len(rows[0]) > 1:
            faces.append(tuple(reversed(rows[0])))
        if len(rows[-1]) > 1:
            faces.append(tuple(rows[-1]))
    return _orient(verts, faces)


def _orient(verts, faces):
    """Flips all faces if the shape is inside out (negative volume)."""
    vol = 0.0
    for f in faces:
        a = verts[f[0]]
        for k in range(1, len(f) - 1):
            vol += a.dot(verts[f[k]].cross(verts[f[k + 1]]))
    if vol < 0:
        faces = [tuple(reversed(f)) for f in faces]
    return verts, faces


def ellipsoid(c, r, rot=None, bands=10, segs=14):
    """An ellipsoid of radii r (x, y, z) at c, turned by rot (a 3x3 Matrix or
    Euler-ish (x, y, z) radians)."""
    rings = []
    for k in range(bands + 1):
        a = math.pi * (k / bands - 0.5)
        s = max(0.0, math.cos(a))
        rings.append([Vector((0, 0, math.sin(a) * r[2])), r[0] * s, r[1] * s, r[1] * s])
    verts, faces = loft(rings, segs, caps=False)
    m = _rot(rot)
    c = v3(c)
    return [c + m @ v for v in verts], faces


def _rot(rot):
    if rot is None:
        return Matrix.Identity(3)
    if isinstance(rot, Matrix):
        return rot
    # (x, y, z) Euler angles in game axes.
    rx, ry, rz = rot
    return Matrix.Rotation(ry, 3, 'Y') @ Matrix.Rotation(rx, 3, 'X') @ Matrix.Rotation(rz, 3, 'Z')


def tube(points, radii, segs=12, steps=4, flat=1.0, caps=True):
    """A round tube through points with a radius at each (a last radius of 0
    makes a point)."""
    rings = [[v3(p), r * flat, r, r] for p, r in zip(points, radii)]
    return loft(catmull(rings, steps) if len(points) > 2 else rings, segs, caps)


def spike(base, bend, tip, r, segs=10):
    """A curved horn or claw from base, bowing towards bend, to a point."""
    base, bend, tip = v3(base), v3(bend), v3(tip)
    mid = base.lerp(tip, 0.5).lerp(bend, 0.5)
    pts = []
    rad = []
    for k in range(9):
        t = k / 8
        p = (1 - t) ** 2 * base + 2 * (1 - t) * t * mid + t * t * tip
        pts.append(p)
        rad.append(r * (1 - t) ** 0.85 + 0.0005)
    rad[-1] = 0.0
    # The third item, (base, tip), lets painters shade it from root to point.
    return tube(pts, rad, segs, steps=1) + ((base, tip),)


def mirror(fn, *args, **kw):
    """Calls fn twice, the second time with every Vector-ish argument
    mirrored in X; returns both results."""
    def m(a):
        if isinstance(a, (tuple, list)) and len(a) == 3 and all(isinstance(x, (int, float)) for x in a):
            return (-a[0], a[1], a[2])
        if isinstance(a, Vector):
            return Vector((-a.x, a.y, a.z))
        if isinstance(a, list) and a and isinstance(a[0], (tuple, list, Vector)):
            return [m(x) for x in a]
        return a
    return [fn(*args, **kw), fn(*[m(a) for a in args], **{k: m(v) for k, v in kw.items()})]


class Model:
    """Collects shapes into groups, then builds the high and low meshes."""

    def __init__(self, name):
        self.name = name
        self.groups = {"body": [], "jaw": [], "carve": []}
        # Hard parts: (verts, faces, material id, bone name).
        self.hard = []
        # Skin folds sculpted into the high mesh only (they reach the game
        # through the normal map): see fold_displace.
        self.folds = []
        # Eyeballs (centre, radius) of the left eye, for painting the iris.
        self.eyes = []
        # (material id, base, tip) of hard parts with a direction (teeth,
        # claws, horns, feathers), for painting along them.
        self.axes = []

    def fold(self, centre, radius, axis, wave, depth, facing=None, face_min=0.0, warp=1.0):
        """Creases across `axis` every `wave` metres, `depth` deep, fading out
        over the ellipsoid `radius` (x, y, z) round centre; mirrored in X.
        facing: only where the surface normal points that way (dot above
        face_min), e.g. (0, -1, 0) for belly scutes."""
        for sx in ((1.0, -1.0) if abs(centre[0]) > 1e-3 else (1.0,)):
            c = (centre[0] * sx, centre[1], centre[2])
            ax = (axis[0] * sx, axis[1], axis[2])
            fc = None if facing is None else (facing[0] * sx, facing[1], facing[2])
            self.folds.append((c, radius, ax, wave, depth, fc, face_min, warp))

    def add(self, group, shape):
        self.groups.setdefault(group, []).append(shape)

    def part(self, shape, mat, bone):
        self.hard.append((shape[0], shape[1], mat, bone))
        if len(shape) > 2:
            self.axes.append((mat, v3(shape[2][0]), v3(shape[2][1])))

    def parts(self, shapes, mat, bone):
        for s in shapes:
            self.part(s, mat, bone)


# --- Blender plumbing -------------------------------------------------------

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    addon_utils.enable("cycles", default_set=True)
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    sc.cycles.samples = 1
    if sc.world is None:
        sc.world = bpy.data.worlds.new("World")
    return sc


def mesh_object(name, shapes, game=True):
    """An object from a list of (verts, faces)."""
    verts, faces = [], []
    for shape in shapes:
        vs, fs = shape[0], shape[1]
        off = len(verts)
        verts.extend(G(*v) if game else v for v in vs)
        faces.extend(tuple(i + off for i in f) for f in fs)
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.validate()
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def activate(ob):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)


def apply_mod(ob, kind, **props):
    activate(ob)
    m = ob.modifiers.new(kind.lower(), kind)
    for k, v in props.items():
        setattr(m, k, v)
    bpy.ops.object.modifier_apply(modifier=m.name)
    return ob


def noise_texture(name, kind, size, **props):
    t = bpy.data.textures.new(name, kind)
    if hasattr(t, "noise_scale"):
        t.noise_scale = size
    for k, v in props.items():
        setattr(t, k, v)
    return t


def sculpt(model, group, voxel, smooth=6, details=()):
    """Fuses a group's shapes into one smooth high-detail mesh. details:
    [(texture, strength)] displacements along the normal."""
    ob = mesh_object(model.name + "_" + group + "_hi", model.groups[group])
    apply_mod(ob, 'REMESH', mode='VOXEL', voxel_size=voxel, adaptivity=0.0)
    carve = model.groups.get("carve") if group == "body" else None
    if carve:
        cut = mesh_object(model.name + "_carve", carve)
        apply_mod(cut, 'REMESH', mode='VOXEL', voxel_size=voxel, adaptivity=0.0)
        apply_mod(ob, 'BOOLEAN', operation='DIFFERENCE', object=cut, solver='MANIFOLD' if 'MANIFOLD' in [i.identifier for i in bpy.types.BooleanModifier.bl_rna.properties['solver'].enum_items] else 'EXACT')
        bpy.data.objects.remove(cut)
        apply_mod(ob, 'REMESH', mode='VOXEL', voxel_size=voxel, adaptivity=0.0)
    if smooth > 0:
        apply_mod(ob, 'LAPLACIANSMOOTH', iterations=smooth, lambda_factor=0.6, use_volume_preserve=True)
    smooth_mesh = ob.copy()
    smooth_mesh.data = ob.data.copy()
    smooth_mesh.name = model.name + "_" + group + "_smooth"
    bpy.context.scene.collection.objects.link(smooth_mesh)
    if model.folds and group in ("body", "jaw"):
        fold_displace(ob, model.folds)
    for tex, strength in details:
        apply_mod(ob, 'DISPLACE', texture=tex, strength=strength, mid_level=0.5, texture_coords='OBJECT', direction='NORMAL')
    ob.data.shade_smooth()
    return ob, smooth_mesh


def _warp(P, k):
    """A cheap smooth pseudo-noise field (-1..1) from a few skewed sines."""
    x, y, z = P[:, 0] * k, P[:, 1] * k, P[:, 2] * k
    return (np.sin(x * 1.7 + y * 0.9 + 1.3) * np.sin(z * 1.3 - x * 0.7 + 0.4)
            + 0.6 * np.sin(y * 2.3 - z * 1.9 + 2.1) * np.sin(x * 2.9 + z * 0.6)
            + 0.35 * np.sin(z * 4.1 + y * 3.3 - x * 2.2)) / 1.95


def fold_displace(ob, folds):
    """Sculpts skin folds (Model.fold) into a high mesh along its normals:
    rounded ridges between sharp creases, wavering a little, fading out at
    the edge of each fold's reach."""
    me = ob.data
    n = len(me.vertices)
    co = np.empty(n * 3, np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(n, 3)
    nr = np.empty(n * 3, np.float32)
    me.vertex_normals.foreach_get("vector", nr)
    nr = nr.reshape(n, 3)
    P = np.stack([co[:, 0], co[:, 2], -co[:, 1]], -1)
    N = np.stack([nr[:, 0], nr[:, 2], -nr[:, 1]], -1)
    off = np.zeros(n, np.float32)
    for c, rad, ax, wave, depth, facing, face_min, warp in folds:
        d = (P - np.array(c, np.float32)) / np.array(rad, np.float32)
        r2 = (d * d).sum(1)
        sel = r2 < 1.0
        if not sel.any():
            continue
        Ps, Ns = P[sel], N[sel]
        w = (1.0 - r2[sel]) ** 2
        if facing is not None:
            f = np.array(facing, np.float32)
            f /= np.linalg.norm(f)
            w = w * smoothstep(face_min, face_min + 0.35, Ns @ f)
        a = np.array(ax, np.float32)
        a /= np.linalg.norm(a)
        ph = (Ps - np.array(c, np.float32)) @ a / wave + _warp(Ps, 3.0 / wave * 0.25) * 0.35 * warp
        v = np.abs(np.sin(ph * math.pi))
        # Rounded tops (v near 1), sharp creases (v near 0); deeper in the middle.
        off[sel] += depth * w * (np.sqrt(v) - 0.65)
    co += np.stack([nr[:, 0], nr[:, 1], nr[:, 2]], -1) * off[:, None]
    me.vertices.foreach_set("co", co.ravel())
    me.update()


def retopo(src, faces, name):
    """A game mesh of about 2 x `faces` triangles following `src`."""
    lo = src.copy()
    lo.data = src.data.copy()
    lo.name = name
    bpy.context.scene.collection.objects.link(lo)
    # Symmetric collapse decimation: dense where the shape needs it (toes,
    # face, claws), sparse on broad flanks.
    activate(lo)
    ratio = min(1.0, faces * 2.0 / max(1, len(lo.data.polygons) * 2.0))
    apply_mod(lo, 'DECIMATE', decimate_type='COLLAPSE', ratio=ratio, use_symmetry=True, symmetry_axis='X', use_collapse_triangulate=True)
    # Pull the new surface back onto the sculpt.
    apply_mod(lo, 'SHRINKWRAP', target=src, wrap_method='NEAREST_SURFACEPOINT')
    lo.data.shade_smooth()
    print("  %s: %d faces" % (name, len(lo.data.polygons)))
    return lo


def hard_object(model, mats):
    """All hard parts as one object with one material slot per id and a
    vertex group per bone."""
    shapes = [(v, f) for v, f, _m, _b in model.hard]
    ob = mesh_object(model.name + "_hard", shapes)
    use_materials(ob, mats)
    me = ob.data
    fi = 0
    vi = 0
    groups = {}
    for v, f, mat, bone in model.hard:
        for _ in f:
            me.polygons[fi].material_index = mat
            fi += 1
        g = groups.get(bone)
        if g is None:
            g = ob.vertex_groups.new(name=bone)
            groups[bone] = g
        g.add(list(range(vi, vi + len(v))), 1.0, 'REPLACE')
        vi += len(v)
    me.shade_smooth()
    return ob


def join(objs, name):
    activate(objs[0])
    for o in objs[1:]:
        o.select_set(True)
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    return ob


# --- Rig ----------------------------------------------------------------------

def armature(name, bones):
    """bones: [(name, parent or None, head (game), tail (game))]."""
    arm = bpy.data.armatures.new(name)
    ob = bpy.data.objects.new(name, arm)
    bpy.context.scene.collection.objects.link(ob)
    activate(ob)
    bpy.ops.object.mode_set(mode='EDIT')
    eb = {}
    for bn, parent, head, tail in bones:
        b = arm.edit_bones.new(bn)
        b.head = G(*head)
        b.tail = G(*tail)
        b.roll = 0.0
        if parent:
            b.parent = eb[parent]
        eb[bn] = b
    bpy.ops.object.mode_set(mode='OBJECT')
    return ob


def skin(mesh_obs, arm, no_auto=()):
    """Heat weights from the armature for each mesh in mesh_obs (bones in
    no_auto are left out), then everything gets an armature modifier."""
    for b in arm.data.bones:
        b.use_deform = b.name not in no_auto
    for ob in mesh_obs:
        activate(arm)
        ob.select_set(True)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.object.parent_set(type='ARMATURE_AUTO')
        if len(ob.vertex_groups) == 0:
            print("  heat weights failed for", ob.name, "- using envelopes")
            bpy.ops.object.parent_set(type='ARMATURE_ENVELOPE')
    for b in arm.data.bones:
        b.use_deform = True


def assign_group(ob, bone):
    g = ob.vertex_groups.get(bone) or ob.vertex_groups.new(name=bone)
    g.add(list(range(len(ob.data.vertices))), 1.0, 'REPLACE')


# --- Baking -------------------------------------------------------------------

def new_image(name, size, float_buffer=False):
    img = bpy.data.images.new(name, size, size, alpha=True, float_buffer=float_buffer)
    img.colorspace_settings.name = 'Non-Color'
    return img


def _set_target(mats, img):
    for m in mats:
        nt = m.node_tree
        node = nt.nodes.get("bake_target") or nt.nodes.new("ShaderNodeTexImage")
        node.name = "bake_target"
        node.image = img
        nt.nodes.active = node


def _emit(mats, build):
    """Rewires every material to emit build(node_tree, material index)."""
    for i, m in enumerate(mats):
        nt = m.node_tree
        for n in list(nt.nodes):
            if n.name != "bake_target":
                nt.nodes.remove(n)
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(em.outputs[0], out.inputs[0])
        sock = build(nt, i)
        if isinstance(sock, tuple):
            em.inputs[0].default_value = sock
        else:
            nt.links.new(sock, em.inputs[0])


def _diffuse(mats):
    for m in mats:
        nt = m.node_tree
        for n in list(nt.nodes):
            if n.name != "bake_target":
                nt.nodes.remove(n)
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bs = nt.nodes.new("ShaderNodeBsdfDiffuse")
        nt.links.new(bs.outputs[0], out.inputs[0])


def _pixels(img):
    a = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(img.size[1], img.size[0], 4)


def make_materials():
    """One material per id, shared by every part so ids survive joining."""
    mats = []
    for i in range(N_MATS):
        m = bpy.data.materials.new("mat%d" % i)
        m.use_nodes = True
        mats.append(m)
    return mats


def use_materials(ob, mats, index=None):
    ob.data.materials.clear()
    for m in mats:
        ob.data.materials.append(m)
    if index is not None:
        for p in ob.data.polygons:
            p.material_index = index


def unwrap(ob, margin=0.004):
    activate(ob)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin, scale_to_bounds=False)
    bpy.ops.uv.pack_islands(rotate=True, margin=margin, shape_method='CONCAVE')
    bpy.ops.object.mode_set(mode='OBJECT')


def bake_maps(lo, hi_objs, size, mats, margin=12, ray=0.25, ao_dist=0.5):
    """Bakes the maps a painter needs, returning numpy arrays (H, W, *):
    pos (game coords), nrm (game coords, from the sculpt), id, ao, noise
    (3 channels), tnormal (tangent-space normal map, 0..1), mask (where the
    UV layout has surface)."""
    sc = bpy.context.scene
    bake = sc.render.bake
    bake.margin = margin
    bake.margin_type = 'EXTEND'
    out = {}

    def run(kind, img, selected=False, samples=1, margin=margin, **kw):
        _set_target(mats, img)
        sc.cycles.samples = samples
        for o in bpy.context.selected_objects:
            o.select_set(False)
        if selected:
            for h in hi_objs:
                h.select_set(True)
        lo.select_set(True)
        bpy.context.view_layer.objects.active = lo
        bake.use_selected_to_active = selected
        bake.cage_extrusion = ray
        bake.max_ray_distance = ray * 2.0
        bpy.ops.object.bake(type=kind, use_selected_to_active=selected, cage_extrusion=ray, max_ray_distance=ray * 2.0, margin=margin, **kw)
        px = _pixels(img)
        # Free each bake image once read: at 2048 px they add up.
        bpy.data.images.remove(img)
        return px

    # Object-space position.
    img = new_image("pos", size, True)
    def pos_nodes(nt, i):
        tc = nt.nodes.new("ShaderNodeTexCoord")
        return tc.outputs["Object"]
    _emit(mats, pos_nodes)
    p = run('EMIT', img)
    out["pos"] = np.stack([p[..., 0], p[..., 2], -p[..., 1]], -1)
    # Coverage mask: bake once with margin 0.
    img = new_image("mask", size, True)
    _emit(mats, lambda nt, i: (1.0, 1.0, 1.0, 1.0))
    m = run('EMIT', img, margin=0)
    out["mask"] = m[..., 0] > 0.5
    # Material id.
    img = new_image("id", size, True)
    _emit(mats, lambda nt, i: ((i + 0.5) / 16.0, 0.0, 0.0, 1.0))
    out["id"] = np.floor(run('EMIT', img)[..., 0] * 16.0).astype(np.int32)
    # Noise channels in object space: broad, medium and a cellular one.
    img = new_image("noise", size, True)
    def noise_nodes(nt, i):
        tc = nt.nodes.new("ShaderNodeTexCoord")
        n1 = nt.nodes.new("ShaderNodeTexNoise")
        n1.inputs["Scale"].default_value = 0.6
        n1.inputs["Detail"].default_value = 4.0
        n2 = nt.nodes.new("ShaderNodeTexNoise")
        n2.inputs["Scale"].default_value = 2.5
        n2.inputs["Detail"].default_value = 3.0
        vo = nt.nodes.new("ShaderNodeTexVoronoi")
        vo.inputs["Scale"].default_value = 1.2
        for n in (n1, n2, vo):
            nt.links.new(tc.outputs["Object"], n.inputs["Vector"])
        comb = nt.nodes.new("ShaderNodeCombineColor")
        nt.links.new(n1.outputs["Fac"], comb.inputs[0])
        nt.links.new(n2.outputs["Fac"], comb.inputs[1])
        nt.links.new(vo.outputs["Distance"], comb.inputs[2])
        return comb.outputs[0]
    _emit(mats, noise_nodes)
    out["noise"] = run('EMIT', img)[..., :3]
    # Finer channels: speckle noise, small cells (distance) and a random
    # value per small cell, for spots, scale-by-scale colour and freckles.
    img = new_image("noise2", size, True)
    def noise2_nodes(nt, i):
        tc = nt.nodes.new("ShaderNodeTexCoord")
        n1 = nt.nodes.new("ShaderNodeTexNoise")
        n1.inputs["Scale"].default_value = 9.0
        n1.inputs["Detail"].default_value = 2.0
        vo = nt.nodes.new("ShaderNodeTexVoronoi")
        vo.inputs["Scale"].default_value = 4.0
        vc = nt.nodes.new("ShaderNodeTexVoronoi")
        vc.inputs["Scale"].default_value = 14.0
        for nd in (n1, vo, vc):
            nt.links.new(tc.outputs["Object"], nd.inputs["Vector"])
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(vc.outputs["Color"], sep.inputs[0])
        comb = nt.nodes.new("ShaderNodeCombineColor")
        nt.links.new(n1.outputs["Fac"], comb.inputs[0])
        nt.links.new(vo.outputs["Distance"], comb.inputs[1])
        nt.links.new(sep.outputs[0], comb.inputs[2])
        return comb.outputs[0]
    _emit(mats, noise2_nodes)
    out["noise2"] = run('EMIT', img)[..., :3]
    # Cavity from the sculpt: creases between scales and folds read darker,
    # ridges lighter (Cycles' pointiness, 0.5 = flat).
    def cav_nodes(nt, i):
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        return geo.outputs["Pointiness"]
    _emit(mats, cav_nodes)
    img = new_image("cavity", size, True)
    out["cavity"] = run('EMIT', img, selected=True)[..., 0]
    # From the sculpt: object-space normals, ambient occlusion, normal map.
    _diffuse(mats)
    img = new_image("onrm", size, True)
    n = run('NORMAL', img, selected=True, normal_space='OBJECT')
    n = n[..., :3] * 2.0 - 1.0
    out["nrm"] = np.stack([n[..., 0], n[..., 2], -n[..., 1]], -1)
    # Ambient occlusion from the sculpt alone: every other mesh (the game
    # mesh itself, working copies) would shadow it.
    hidden = []
    for o in bpy.context.scene.objects:
        if o.type == 'MESH' and o not in hi_objs:
            hidden.append((o, o.hide_render, o.visible_diffuse, o.visible_shadow, o.visible_glossy))
            o.visible_diffuse = o.visible_shadow = o.visible_glossy = False
            if o is not lo:
                o.hide_render = True
    sc.world.light_settings.distance = ao_dist
    img = new_image("ao", size, True)
    ao = run('AO', img, selected=True, samples=96)[..., 0]
    out["ao"] = _blur(ao, 2)
    for o, hr, vd, vs, vg in hidden:
        o.hide_render, o.visible_diffuse, o.visible_shadow, o.visible_glossy = hr, vd, vs, vg
    img = new_image("tnrm", size, False)
    out["tnormal"] = run('NORMAL', img, selected=True, normal_space='TANGENT')[..., :3]
    return out


def fill(a, mask):
    """Fills everything outside mask (where no surface is) by pull-push
    from the islands' own colours, so mipmaps never bleed the background
    into the seams."""
    c = np.where(mask[..., None], a, 0.0).astype(np.float32)
    w = mask.astype(np.float32)
    pyr = []
    while True:
        pyr.append((c, w))
        if c.shape[0] < 2 or c.shape[1] < 2:
            break
        h2, w2 = c.shape[0] // 2, c.shape[1] // 2
        c = c[:h2 * 2, :w2 * 2].reshape(h2, 2, w2, 2, -1).sum((1, 3))
        w = w[:h2 * 2, :w2 * 2].reshape(h2, 2, w2, 2).sum((1, 3))
    out = pyr[-1][0] / np.maximum(pyr[-1][1], 1e-6)[..., None]
    for c, w in reversed(pyr[:-1]):
        up = np.repeat(np.repeat(out, 2, 0), 2, 1)[:c.shape[0], :c.shape[1]]
        out = np.where((w > 0)[..., None], c / np.maximum(w, 1e-6)[..., None], up)
    return out


def grow(mask, r):
    """The mask spread by r pixels (the bake margin)."""
    m = mask.copy()
    for _ in range(r):
        m = m | np.roll(m, 1, 0) | np.roll(m, -1, 0) | np.roll(m, 1, 1) | np.roll(m, -1, 1)
    return m


def _blur(a, r):
    """A small box blur (r passes of 3 taps each way)."""
    for _ in range(r):
        a = (np.roll(a, 1, 0) + a + np.roll(a, -1, 0)) / 3.0
        a = (np.roll(a, 1, 1) + a + np.roll(a, -1, 1)) / 3.0
    return a


def save_png(path, rgba):
    """Writes an (H, W, 3 or 4) float array (0..1) as a PNG."""
    h, w = rgba.shape[:2]
    if rgba.shape[2] == 3:
        rgba = np.concatenate([rgba, np.ones((h, w, 1), np.float32)], -1)
    img = bpy.data.images.new("out", w, h, alpha=True)
    img.colorspace_settings.name = 'Non-Color'
    img.pixels.foreach_set(np.clip(rgba, 0, 1).astype(np.float32).ravel())
    img.filepath_raw = path
    img.file_format = 'PNG'
    img.save()
    bpy.data.images.remove(img)


def srgb(c):
    return np.array(c, np.float32)


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def lerp(a, b, t):
    t = np.asarray(t)[..., None] if np.ndim(t) else t
    return a + (b - a) * t


def export(lo, arm, path):
    """Exports the skinned game mesh and its skeleton (no materials)."""
    apply_mod(lo, 'TRIANGULATE')
    activate(lo)
    bpy.ops.object.vertex_group_limit_total(group_select_mode='ALL', limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode='ALL', lock_active=False)
    lo.data.materials.clear()
    for o in bpy.context.selected_objects:
        o.select_set(False)
    lo.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', use_selection=True, export_materials='NONE',
        export_tangents=True, export_normals=True, export_texcoords=True, export_skins=True,
        export_animations=False, export_yup=True, export_apply=False)
