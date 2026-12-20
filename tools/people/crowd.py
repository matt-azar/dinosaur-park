"""Rig a fal crowd character to the owner's skeleton for the near-camera crowd (item-195).

    MESHOPT_LIBRARY=... uv run --with numpy --with scipy --with pillow --with xatlas \
        python tools/people/crowd.py STAGE/crowd_polo.glb 0 assets/standalone/people

Writes people/rigged_<TYPE>.glb, its albedo and its skin mask beside the crowd meshes.
The character comes from tools/environment/generate.py (HUMANS) in the owner's T pose.
It takes the owner's skeleton and bind matrices unchanged from
assets/standalone/owner/owner_park.glb and no clips: the game poses it with the owner's own
rig and clips (src/presentation/animation/owner_rig.zig, shared in models.zig `load`),
and its skin weights from the owner's mesh
(warped onto his proportions first, as owner.py does with the mannequin).

The clothing masks follow the crowd's convention (src/viewer/shaders/model.frag
paintPerson): vertex color red = shirt, green = pants, a negative second UV = hair, and
the mask picture holds skin coverage (red) and skin shading (green). The game tints
each guest's shirt, pants, hair and skin from those masks.
"""
import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

sys.path.insert(0, str(Path(__file__).resolve().parent))
from owner import Rig, accessor, adjacency, owner_mesh, simplify, warp, weights_for  # noqa: E402

TRIANGLES = 2500
TEXTURE = 512
OWNER = Path(__file__).resolve().parents[2] / "assets/standalone/owner/owner_park.glb"

# What each crowd type wears where the masks look for it (types as in people.zig, sources
# from tools/environment/generate.py CROWDS). Bald heads get no hair mask, a hat's crown is
# not hair (the reference comes from the back of the head under it), dresses have no
# pants, and shorts and skirts take their color from just below the waist.
BALD = {2, 10}
# The boy's cap comes down to his collar at the back: his hair is not tinted either.
NO_HAIR = BALD | {8}
HATS = {1, 3, 4, 5, 8, 12, 14, 15, 16}
DRESSES = {5, 9}
SHORT = {1, 3, 4, 7, 8, 11}
CHILDREN = {8, 9}
# Long hair under a wide brim: the hair's reference is taken from where it hangs down the
# back below the hat, since the back of the head under the brim is in the hat's shadow.
HAIR_DOWN_BACK = {5}
# Hair that reaches below the usual no-hat window (from 90% of the height): the bob's
# lowest height, as a share of the height. Its sides are much darker than the lit crown,
# so the back of the head gives a second reference.
HAIR_FROM = {11: .80}


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def rasterize(values, uv, tri, size):
    """Interpolate per-vertex values over the UV atlas. Unused texels take the nearest used one."""
    out = np.zeros((size, size, values.shape[1]), np.float32)
    valid = np.zeros((size, size), bool)
    px = uv * size
    for t in tri:
        p = px[t]
        lo = np.maximum(np.floor(p.min(0)).astype(int), 0)
        hi = np.minimum(np.ceil(p.max(0)).astype(int) + 1, size)
        if (hi <= lo).any():
            continue
        y, x = np.mgrid[lo[1]:hi[1], lo[0]:hi[0]]
        edges = (p[1:] - p[0]).T
        if abs(np.linalg.det(edges)) < 1e-9:
            continue
        ab = (np.stack((x + .5, y + .5), -1) - p[0]) @ np.linalg.inv(edges).T
        inside = (ab.min(-1) >= -0.02) & (ab.sum(-1) <= 1.02)
        out[y[inside], x[inside]] = values[t[0]] + ab[inside] @ (values[t[1:]] - values[t[0]])
        valid[y[inside], x[inside]] = True
    near = distance_transform_edt(~valid, return_distances=False, return_indices=True)
    return out[tuple(near)], valid


def closest_on_triangles(p, a, b, c):
    """The closest point to each p on triangle (a, b, c), as barycentric weights (Ericson 5.1.5)."""
    ab, ac, ap = b - a, c - a, p - a
    d1, d2 = (ab * ap).sum(-1), (ac * ap).sum(-1)
    bp = p - b
    d3, d4 = (ab * bp).sum(-1), (ac * bp).sum(-1)
    cp = p - c
    d5, d6 = (ab * cp).sum(-1), (ac * cp).sum(-1)
    va, vb, vc = d3 * d6 - d5 * d4, d5 * d2 - d1 * d6, d1 * d4 - d3 * d2
    denom = va + vb + vc
    v = np.where(np.abs(denom) > 1e-20, vb / np.where(np.abs(denom) > 1e-20, denom, 1), 0)
    w = np.where(np.abs(denom) > 1e-20, vc / np.where(np.abs(denom) > 1e-20, denom, 1), 0)
    out = np.stack((1 - v - w, v, w), -1)

    def put(mask, bary):
        out[mask] = bary[mask] if bary.ndim == out.ndim else bary

    def safe(x, y):
        return np.clip(x / np.where(np.abs(y) > 1e-20, y, 1), 0, 1)

    zero, one = np.zeros_like(d1), np.ones_like(d1)
    # Edges, then corners, so a corner region wins over its edges.
    t = safe(d1, d1 - d3)
    put((vc <= 0) & (d1 >= 0) & (d3 <= 0), np.stack((1 - t, t, zero), -1))
    t = safe(d2, d2 - d6)
    put((vb <= 0) & (d2 >= 0) & (d6 <= 0), np.stack((1 - t, zero, t), -1))
    t = safe(d4 - d3, (d4 - d3) + (d5 - d6))
    put((va <= 0) & (d4 - d3 >= 0) & (d5 - d6 >= 0), np.stack((zero, 1 - t, t), -1))
    put((d1 <= 0) & (d2 <= 0), np.stack((one, zero, zero), -1))
    put((d3 >= 0) & (d4 <= d3), np.stack((zero, one, zero), -1))
    put((d6 >= 0) & (d5 <= d6), np.stack((zero, zero, one), -1))
    return out


def surface_uv(v, uv, tri, points, candidates=12, chunk=65536):
    """The source UV at the point of the source surface nearest each point.

    The nearest source vertex alone smears thin details (the mechanic's stripe) into the
    blotches of the vertices around them: the reduced surface sits off the source, and a
    vertex's UV is one corner of several triangles."""
    from scipy.spatial import cKDTree
    a, b, c = v[tri[:, 0]], v[tri[:, 1]], v[tri[:, 2]]
    # Triangles near each point: by center, with enough candidates that a long thin one is among them.
    centers = cKDTree((a + b + c) / 3)
    out = np.empty((len(points), 2), np.float32)
    for lo in range(0, len(points), chunk):
        p = points[lo:lo + chunk]
        near = centers.query(p, k=candidates)[1]
        pp = np.repeat(p[:, None], candidates, 1)
        bary = closest_on_triangles(pp, a[near], b[near], c[near])
        q = bary[..., 0:1] * a[near] + bary[..., 1:2] * b[near] + bary[..., 2:3] * c[near]
        best = np.argmin(((q - pp) ** 2).sum(-1), 1)
        rows = np.arange(len(p))
        t, w = tri[near[rows, best]], bary[rows, best]
        out[lo:lo + chunk] = (w[:, :, None] * uv[t]).sum(1)
    return out


def remesh(v, n, uv, tri, picture_bytes):
    """Weld, reduce to the crowd budget, unwrap afresh and bake the color from the source.

    Hunyuan atlases have thousands of islands: reduced with their seams kept the mesh stays
    near 6,000 triangles, and reduced across them about 6% of its surface smears color from
    the wrong island. A new atlas from xatlas, colored from the nearest point of the source
    surface, has neither."""
    import xatlas
    _, first, weld = np.unique(np.round(v / 1e-5).astype(np.int64), axis=0, return_index=True, return_inverse=True)
    weld = weld.ravel()
    wv = v[first]
    wn = np.zeros_like(wv)
    np.add.at(wn, weld, n)
    wn /= np.maximum(np.linalg.norm(wn, axis=1, keepdims=True), 1e-9)
    wt = weld[tri]
    wt = wt[(wt[:, 0] != wt[:, 1]) & (wt[:, 1] != wt[:, 2]) & (wt[:, 0] != wt[:, 2])]
    small = simplify(wv, wn, np.zeros((len(wv), 2), np.float32), wt, TRIANGLES, False)
    used, inverse = np.unique(small, return_inverse=True)
    small = inverse.reshape(-1, 3)
    sv = wv[used].astype(np.float32)
    # Smooth normals of the reduced surface, by area.
    face = np.cross(sv[small[:, 1]] - sv[small[:, 0]], sv[small[:, 2]] - sv[small[:, 0]])
    sn = np.zeros_like(sv)
    for k in range(3):
        np.add.at(sn, small[:, k], face)
    length = np.linalg.norm(sn, axis=1, keepdims=True)
    sn = np.where(length > 1e-9, sn / np.maximum(length, 1e-9), [0.0, 1.0, 0.0])
    atlas = xatlas.Atlas()
    atlas.add_mesh(sv, small.astype(np.uint32))
    pack_options = xatlas.PackOptions()
    pack_options.resolution = TEXTURE
    pack_options.padding = 2
    atlas.generate(pack_options=pack_options)
    vmap, faces, auv = atlas[0]
    pv, pn = sv[vmap], sn[vmap]
    # Color each texel from the point of the source surface nearest its point on the reduced one.
    points, valid = rasterize(pv.astype(np.float32), auv, faces, TEXTURE)
    source = np.asarray(Image.open(io.BytesIO(picture_bytes)).convert("RGB"))
    h, w = source.shape[:2]
    suv = surface_uv(v, uv, tri, points.reshape(-1, 3))
    color = source[np.clip((suv[:, 1] * h).astype(int), 0, h - 1), np.clip((suv[:, 0] * w).astype(int), 0, w - 1)]
    img = Image.fromarray(color.reshape(TEXTURE, TEXTURE, 3).astype(np.uint8))
    out = io.BytesIO()
    img.save(out, "PNG", optimize=True)
    return pv, pn, auv.astype(np.float32), faces.astype(np.int64), out.getvalue()


def masks(v, uv, tri, albedo, type_id=0):
    """Shirt, pants and hair per vertex, skin coverage and shading per texel."""
    h = v[:, 1].max()
    y, x = v[:, 1] / h, v[:, 0] / h
    size = albedo.shape[0]
    rgb = albedo.astype(np.float32) / 255
    at = rgb[np.clip((uv[:, 1] * size).astype(int), 0, size - 1), np.clip((uv[:, 0] * size).astype(int), 0, size - 1)]

    def reference(sel):
        return np.median(at[sel], 0)

    head_z = np.median(v[(y > .85), 2])
    chest_z = np.median(v[(y > .60) & (y < .74) & (np.abs(x) < .07), 2])
    # The front of the chest: long hair and packs hang down the back.
    # Off the middle, where cameras and binoculars hang.
    torso = (y > .60) & (y < .74) & (np.abs(x) < .07) & (np.abs(x) > .025) & (v[:, 2] > chest_z)
    legs = ((y > .40) & (y < .47) if type_id in SHORT else (y > .18) & (y < .42)) & (np.abs(x) < .09)
    crown = (y > .975)
    hat_c = np.median(at[crown], 0)
    if type_id in HAIR_DOWN_BACK:
        crown = (y > .72) & (y < .80) & (np.abs(x) < .04) & (v[:, 2] < head_z - .04 * h)
    elif type_id in HATS:
        crown = (y > .85) & (y < .91) & (v[:, 2] < head_z - .02 * h)
    # A child's head is a larger share of the height: the face sits lower.
    face = ((y > .83) & (y < .88) if type_id in CHILDREN else (y > .875) & (y < .925)) & (np.abs(x) < .03) & (v[:, 2] > head_z)
    shirt_c, pants_c, hair_c, skin_c = reference(torso), reference(legs), reference(crown), reference(face)
    print("  shirt %s pants %s hair %s skin %s" % tuple(np.round(c * 255).astype(int) for c in (shirt_c, pants_c, hair_c, skin_c)))

    def near(c, color, lo=.12, hi=.30):
        return 1 - smooth(lo, hi, np.linalg.norm(c - color, axis=-1))

    a, deg = adjacency(tri, len(v))
    shirt = near(at, shirt_c) * smooth(.26 if type_id in DRESSES else .44, .30 if type_id in DRESSES else .48, y) * (1 - smooth(.83, .86, y))
    pants = near(at, pants_c) * (1 - smooth(.50, .54, y)) * smooth(.04, .07, y)
    if type_id in DRESSES:
        pants = np.zeros_like(pants)
    if type_id in NO_HAIR:
        hair = np.zeros(len(v))
    elif type_id in HATS:
        # Hair below the hat: at the back and sides, never the crown.
        hair = near(at, hair_c, .08, .18) * smooth(.64, .68, y) * (1 - smooth(.92, .94, y)) * smooth(-.01, .03, head_z - v[:, 2] + .03 * h)
        # Not the hat or the collar when they are near the hair's color.
        mine = np.linalg.norm(at - hair_c, axis=-1)
        hair *= (mine < np.linalg.norm(at - hat_c, axis=-1)) & (mine < np.linalg.norm(at - shirt_c, axis=-1)) & (np.abs(x) < .10)
    else:
        low = HAIR_FROM.get(type_id, .90)
        hair = near(at, hair_c, .08, .18)
        if type_id in HAIR_FROM:
            back = reference((y > .88) & (y < .95) & (v[:, 2] < head_z))
            hair = np.maximum(hair, near(at, back, .06, .14))
        hair *= smooth(low, low + .03, y)
    m = np.stack((shirt, pants, hair), 1)
    for _ in range(2):
        m = 0.5 * m + 0.5 * (a @ m) / deg[:, None]
    shirt, pants, hair = m.T

    # Skin per texel: chroma near the face's and bright enough, away from the clothes.
    region, _ = rasterize(np.column_stack((y, shirt, pants)), uv, tri, size)
    light = rgb @ [.2126, .7152, .0722]
    lum = skin_c @ [.2126, .7152, .0722]
    chroma = rgb / np.maximum(rgb.sum(-1, keepdims=True), .01)
    dist = np.linalg.norm(chroma - skin_c / skin_c.sum(), axis=-1)
    cover = (1 - smooth(.035, .09, dist)) * smooth(.30, .60, light / lum)
    cover *= 1 - np.clip(region[..., 1] + region[..., 2], 0, 1) * .8
    cover *= 1 - smooth(.955, .975, region[..., 0])     # the crown keeps the hair
    shade = np.clip(light / lum / 1.55, 0, 1)
    skin = np.stack((cover, shade * (cover > .001), np.zeros_like(cover)), -1)
    return shirt, pants, hair, Image.fromarray(np.rint(np.clip(skin, 0, 1) * 255).astype(np.uint8))


def build(source, type_id, out_dir):
    out_dir = Path(out_dir)
    stem = "rigged_%d" % int(type_id)
    rig = Rig(OWNER)
    v0, n0, uv0, tri0, pics = owner_mesh(source)
    v, n, uv, tri, color = remesh(v0, n0, uv0, tri0, pics["color"])
    v[:, 1] -= v[:, 1].min()
    v[:, 0] -= (v[:, 0].min() + v[:, 0].max()) / 2
    v[:, 2] -= np.median(v[v[:, 1] < 0.05 * v[:, 1].max()][:, 2]) - np.median(rig.v[rig.v[:, 1] < 0.1][:, 2])
    v *= rig.v[:, 1].max() / v[:, 1].max()
    print("%s: %d triangles, %d vertices, %.2f m tall" % (stem, len(tri), len(v), v[:, 1].max()))
    joints, weights = weights_for(warp(v, rig), n, tri, rig)
    albedo = np.asarray(Image.open(io.BytesIO(color)).convert("RGB"))
    shirt, pants, hair, skin = masks(v, uv, tri, albedo, int(type_id))
    if int(type_id) >= 12:
        # Staff wear their uniform's own colors, as the crowd's staff meshes do (types 12-17).
        shirt, pants = np.zeros_like(shirt), np.zeros_like(pants)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / (stem + ".png")).write_bytes(color)
    skin.save(out_dir / (stem + "_mask.png"), optimize=True)

    binary = bytearray()
    views, accessors = [], []

    def add(data, dtype, component, shape, bounds=False):
        arr = np.ascontiguousarray(data, dtype=dtype)
        binary.extend(bytes(-len(binary) % 4))
        views.append(dict(buffer=0, byteOffset=len(binary), byteLength=arr.nbytes))
        binary.extend(arr.tobytes())
        item = dict(bufferView=len(views) - 1, componentType=component, count=len(arr), type=shape)
        if bounds:
            flat = np.atleast_2d(arr) if arr.ndim > 1 else arr[:, None]
            item.update(min=flat.min(0).tolist(), max=flat.max(0).tolist())
        accessors.append(item)
        return len(accessors) - 1

    colors = np.clip(np.column_stack((shirt, pants, np.zeros_like(shirt), np.ones_like(shirt))), 0, 1)
    n = n / np.linalg.norm(n, axis=1, keepdims=True)
    uv2 = np.column_stack((np.zeros(len(v)), np.where(hair > .5, -1.0, 1.0)))
    attrs = dict(POSITION=add(v, "<f4", 5126, "VEC3", True), NORMAL=add(n, "<f4", 5126, "VEC3"),
                 TEXCOORD_0=add(uv, "<f4", 5126, "VEC2"), TEXCOORD_1=add(uv2, "<f4", 5126, "VEC2"),
                 COLOR_0=add(colors, "<f4", 5126, "VEC4"), JOINTS_0=add(joints, "<u2", 5123, "VEC4"),
                 WEIGHTS_0=add(weights, "<f4", 5126, "VEC4"))
    prim = dict(attributes=attrs, indices=add(tri.ravel(), "<u2", 5123, "SCALAR"), material=0)
    material = dict(name=stem, doubleSided=True,
                    extras=dict(palette="palette.png", skin_mask=stem + "_mask.png"),
                    pbrMetallicRoughness=dict(baseColorTexture=dict(index=0), metallicFactor=0.0, roughnessFactor=0.82))

    # The owner's skeleton and bind matrices, byte for byte. No clips: the game takes the
    # rig and clips from owner_park.glb itself (models.zig `load`).
    nodes = json.loads(json.dumps(rig.nodes))
    nodes[rig.mesh_node] = dict(name=stem, mesh=0, skin=0)
    skin = dict(rig.doc["skins"][0])
    skin["inverseBindMatrices"] = add(accessor(rig.doc, rig.blob, skin["inverseBindMatrices"]), "<f4", 5126, "MAT4")

    binary.extend(bytes(-len(binary) % 4))
    scene_nodes = [i for i in range(len(nodes)) if i not in {c for nd in nodes for c in nd.get("children", [])}]
    gltf = dict(asset=dict(version="2.0", generator="Dinosaur Park tools/people/crowd.py",
                           extras=dict(credits="Skeleton: Universal Animation Library 1 and 2 by Quaternius, CC0")),
                scene=0, scenes=[dict(nodes=scene_nodes)], nodes=nodes, meshes=[dict(name=stem, primitives=[prim])],
                skins=[skin], materials=[material], textures=[dict(source=0)], images=[dict(uri=stem + ".png")],
                buffers=[dict(byteLength=len(binary))], bufferViews=views, accessors=accessors)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    path = out_dir / (stem + ".glb")
    path.write_bytes(struct.pack("<4sIII4s", b"glTF", 2, 28 + len(text) + len(binary), len(text), b"JSON")
                     + text + struct.pack("<I4s", len(binary), b"BIN\0") + binary)
    print("wrote %s, %.2f MB; shirt %.0f%%, pants %.0f%%, hair %.0f%% of vertices" % (
        path, path.stat().st_size / 1e6, 100 * (shirt > .5).mean(), 100 * (pants > .5).mean(), 100 * (hair > .5).mean()))


if __name__ == "__main__":
    build(*sys.argv[1:4])
