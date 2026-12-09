"""Reduce a dense generated mesh and paint a new picture for the reduced one.

The usual route (simplify.py) keeps the source's own UV layout. A generated
mesh's layout is thousands of scraps, so the simplifier either cannot remove
much or drags picture across scrap borders: walls come out smeared. For the
models in prepare.py's DETAIL (Matt, 2026-12-09: the Resort Hotel at the most
detail) this module instead

1. welds the source by position and simplifies its shape alone,
2. lays the result out again: faces are grouped into flat-ish charts by the
   way they face, each chart is projected on its own plane and all are packed
   at one scale (no library needed; buildings are mostly flat faces),
3. paints every texel of the new picture from the nearest point of the dense
   source that faces the same way, and fills the gaps between charts.

Edges between charts are hard, shading inside a chart is smooth.
"""

import numpy as np
from PIL import Image
from scipy import ndimage as ndi
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

from simplify import simplify

PAD = 2  # texels kept clear round each chart


def weld(pos, indices):
    key = np.round(pos * 2e4).astype(np.int64)
    _, first, inverse = np.unique(key, axis=0, return_index=True, return_inverse=True)
    tri = inverse.ravel()[indices.reshape(-1, 3)]
    keep = (tri[:, 0] != tri[:, 1]) & (tri[:, 1] != tri[:, 2]) & (tri[:, 0] != tri[:, 2])
    return pos[first], tri[keep]


def face_normals(pos, tri):
    n = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    area = np.linalg.norm(n, axis=1)
    return n / np.maximum(area, 1e-20)[:, None], area / 2


def charts(pos, tri):
    """Group faces that share an edge and face the same way (one of six)."""
    normal, area = face_normals(pos, tri)
    bucket = np.abs(normal).argmax(1) * 2 + (normal[np.arange(len(tri)), np.abs(normal).argmax(1)] < 0)
    edges = np.sort(np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]]), axis=1)
    face = np.tile(np.arange(len(tri)), 3)
    order = np.lexsort((edges[:, 1], edges[:, 0]))
    edges, face = edges[order], face[order]
    same = (edges[1:] == edges[:-1]).all(1)
    a, b = face[:-1][same], face[1:][same]
    join = bucket[a] == bucket[b]
    graph = coo_matrix((np.ones(join.sum()), (a[join], b[join])), shape=(len(tri), len(tri)))
    count, label = connected_components(graph, directed=False)
    return count, label, normal, area


def tighten(pos, tri, label, normal, area):
    """Cut charts that fill little of their own rectangle (frames, L shapes,
    rings of railing) in two across their longer side, again and again."""
    centre = pos[tri].mean(1)
    groups = [np.nonzero(label == c)[0] for c in range(label.max() + 1)]
    done = []
    while groups:
        faces = groups.pop()
        if len(faces) < 8:
            done.append(faces)
            continue
        n = (normal[faces] * area[faces, None]).sum(0)
        n /= max(np.linalg.norm(n), 1e-20)
        up = np.array([1.0, 0, 0]) if abs(n[1]) > 0.9 else np.array([0, 1.0, 0])
        t = np.cross(up, n)
        t /= max(np.linalg.norm(t), 1e-20)
        b = np.cross(n, t)
        corners = pos[tri[faces]].reshape(-1, 3)
        flat = np.column_stack((corners @ t, corners @ b))
        size = np.ptp(flat, axis=0)
        if area[faces].sum() > 0.45 * size[0] * size[1] or size.max() < 0.01:
            done.append(faces)
            continue
        axis = t if size[0] >= size[1] else b
        along = centre[faces] @ axis
        cut = (along.min() + along.max()) / 2
        left = along < cut
        if left.all() or not left.any():
            done.append(faces)
            continue
        groups += [faces[left], faces[~left]]
    out = np.zeros(len(tri), np.int64)
    for i, faces in enumerate(done):
        out[faces] = i
    return out, len(done)


def unwrap(pos, tri, pixels):
    count, label, normal, area = charts(pos, tri)
    label, count = tighten(pos, tri, label, normal, area)
    # One plane per chart, from its area-weighted facing.
    mean = np.zeros((count, 3))
    np.add.at(mean, label, normal * area[:, None])
    mean /= np.maximum(np.linalg.norm(mean, axis=1, keepdims=True), 1e-20)
    # Turn each chart in its plane to the narrowest rectangle round it (of
    # the directions of its own edges, at most 24 tried): slanted slivers then
    # fill their rectangles instead of crossing them.
    up = np.where(np.abs(mean[:, 1:2]) > 0.9, [[1.0, 0, 0]], [[0, 1.0, 0]])
    tangent = np.cross(up, mean)
    tangent /= np.maximum(np.linalg.norm(tangent, axis=1, keepdims=True), 1e-20)
    order = np.argsort(label, kind="stable")
    starts = np.r_[0, np.cumsum(np.bincount(label, minlength=count))]
    for c in range(count):
        faces = order[starts[c] : starts[c + 1]]
        n, t = mean[c], tangent[c]
        b = np.cross(n, t)
        corners = pos[tri[faces]].reshape(-1, 3)
        flat = np.column_stack((corners @ t, corners @ b))
        edges = (np.roll(flat.reshape(-1, 3, 2), -1, axis=1) - flat.reshape(-1, 3, 2)).reshape(-1, 2)
        reach = np.linalg.norm(edges, axis=1)
        pick = np.argsort(-reach)[:24]
        angles = np.arctan2(edges[pick, 1], edges[pick, 0])
        co, si = np.cos(angles), np.sin(angles)
        x = flat[:, 0:1] * co + flat[:, 1:2] * si
        y = -flat[:, 0:1] * si + flat[:, 1:2] * co
        best = (np.ptp(x, axis=0) * np.ptp(y, axis=0)).argmin()
        tangent[c] = t * co[best] + b * si[best]
    bitangent = np.cross(mean, tangent)

    # Split vertices per chart.
    corner_chart = np.repeat(label, 3)
    corner_vertex = tri.ravel()
    pair = corner_chart.astype(np.int64) * len(pos) + corner_vertex
    unique, new_index = np.unique(pair, return_inverse=True)
    v_chart = (unique // len(pos)).astype(np.int64)
    v_old = (unique % len(pos)).astype(np.int64)
    new_pos = pos[v_old]
    new_tri = new_index.reshape(-1, 3)
    flat = np.column_stack(
        ((new_pos * tangent[v_chart]).sum(1), (new_pos * bitangent[v_chart]).sum(1))
    )
    low = np.full((count, 2), np.inf)
    high = np.full((count, 2), -np.inf)
    np.minimum.at(low, v_chart, flat)
    np.maximum.at(high, v_chart, flat)
    size = high - low
    flat -= low[v_chart]

    # Smooth normals inside a chart.
    new_norm = np.zeros_like(new_pos)
    for k in range(3):
        np.add.at(new_norm, new_tri[:, k], normal * area[:, None])
    new_norm /= np.maximum(np.linalg.norm(new_norm, axis=1, keepdims=True), 1e-20)

    order = np.argsort(-size[:, 1])

    def pack(density):
        w = np.ceil(size[:, 0] * density).astype(int) + 2 * PAD
        h = np.ceil(size[:, 1] * density).astype(int) + 2 * PAD
        if w.max() > pixels:
            return None
        origin = np.zeros((count, 2), int)
        x = y = shelf = 0
        for c in order:
            if x + w[c] > pixels:
                x, y, shelf = 0, y + shelf, 0
            if y + h[c] > pixels:
                return None
            origin[c] = (x, y)
            x += w[c]
            shelf = max(shelf, h[c])
        return origin

    lo, hi = 1.0, 4000.0
    for _ in range(26):
        mid = (lo + hi) / 2
        if pack(mid) is None:
            hi = mid
        else:
            lo = mid
    origin = pack(lo)
    boxes = ((np.ceil(size[:, 0] * lo) + 2 * PAD) * (np.ceil(size[:, 1] * lo) + 2 * PAD)).sum()
    print(f"unwrap: faces fill {area.sum() * lo * lo / pixels ** 2:.0%} of the picture, chart rectangles {boxes / pixels ** 2:.0%}, bare rectangles {(size.prod(1) * lo * lo).sum() / pixels ** 2:.0%}")
    texel = flat * lo + origin[v_chart] + PAD
    return new_pos, new_norm, texel, new_tri, lo, count


def paint(pos, tri, texel, source, pixels, spread):
    """source = (points, normals, colours) of the dense mesh."""
    where = np.full((pixels, pixels), -1, np.int64)
    place = np.zeros((pixels, pixels, 3), np.float32)
    normal, _ = face_normals(pos, tri)
    for f in range(len(tri)):
        a, b, c = texel[tri[f]]
        x0 = max(int(np.floor(min(a[0], b[0], c[0]) - 1)), 0)
        x1 = min(int(np.ceil(max(a[0], b[0], c[0]) + 1)), pixels - 1)
        y0 = max(int(np.floor(min(a[1], b[1], c[1]) - 1)), 0)
        y1 = min(int(np.ceil(max(a[1], b[1], c[1]) + 1)), pixels - 1)
        if x1 < x0 or y1 < y0:
            continue
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        det = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(det) < 1e-12:
            continue
        u = ((b[1] - c[1]) * (gx - c[0]) + (c[0] - b[0]) * (gy - c[1])) / det
        v = ((c[1] - a[1]) * (gx - c[0]) + (a[0] - c[0]) * (gy - c[1])) / det
        w = 1 - u - v
        # A texel belongs if its centre is within about a texel of the face.
        slack = 1.2 / max(np.sqrt(abs(det)), 1e-6)
        inside = (u >= -slack) & (v >= -slack) & (w >= -slack)
        strict = (u >= 0) & (v >= 0) & (w >= 0)
        block = where[y0 : y1 + 1, x0 : x1 + 1]
        take = strict | (inside & (block < 0))
        if not take.any():
            continue
        uvw = np.clip(np.stack((u, v, w), -1), 0, 1)
        uvw /= uvw.sum(-1, keepdims=True)
        p = uvw[..., 0:1] * pos[tri[f, 0]] + uvw[..., 1:2] * pos[tri[f, 1]] + uvw[..., 2:3] * pos[tri[f, 2]]
        block[take] = f
        place[y0 : y1 + 1, x0 : x1 + 1][take] = p[take]
    ys, xs = np.nonzero(where >= 0)
    points, s_normal, s_colour = source
    tree = cKDTree(points)
    query = place[ys, xs]
    want = normal[where[ys, xs]]
    colour = np.zeros((len(query), 3), np.float32)
    for start in range(0, len(query), 400000):
        q = query[start : start + 400000]
        dist, near = tree.query(q, k=16, workers=-1)
        agree = (s_normal[near] * want[start : start + 400000, None, :]).sum(-1) > 0.6
        # The source is finer than the new picture: average what lies within
        # about a texel and faces the same way (point sampling speckles), and
        # fall back on the nearest point when nothing does.
        weight = agree * np.exp(-((dist / spread) ** 2)) + 1e-9 * (dist <= dist[:, :1])
        colour[start : start + 400000] = (s_colour[near] * weight[..., None]).sum(1) / weight.sum(1, keepdims=True)
    image = np.zeros((pixels, pixels, 3), np.float32)
    image[ys, xs] = colour
    _, (iy, ix) = ndi.distance_transform_edt(where < 0, return_indices=True)
    return image[iy, ix]


def samples(pos, uv, tri, image):
    """Points all over the dense source with the picture's colour there."""
    weights = np.array(
        [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1 / 3, 1 / 3, 1 / 3], [0.5, 0.5, 0], [0, 0.5, 0.5], [0.5, 0, 0.5]]
    )
    p = np.einsum("sk,fkd->fsd", weights, pos[tri]).reshape(-1, 3)
    t = np.einsum("sk,fkd->fsd", weights, uv[tri]).reshape(-1, 2)
    normal, _ = face_normals(pos, tri)
    pixels = np.asarray(image, np.float32) / 255
    h, w = pixels.shape[:2]
    x = np.clip((t[:, 0] % 1.0) * w, 0, w - 1).astype(int)
    y = np.clip((t[:, 1] % 1.0) * h, 0, h - 1).astype(int)
    return p.astype(np.float32), np.repeat(normal, len(weights), axis=0).astype(np.float32), pixels[y, x]


def rebake(pos, norm, uv, indices, image, budget, pixels):
    source = samples(pos, uv, indices.reshape(-1, 3), image)
    wpos, wtri = weld(pos, indices)
    wnorm = np.zeros_like(wpos)
    fn, area = face_normals(wpos, wtri)
    for k in range(3):
        np.add.at(wnorm, wtri[:, k], fn * area[:, None])
    wnorm /= np.maximum(np.linalg.norm(wnorm, axis=1, keepdims=True), 1e-20)
    blank = np.zeros((len(wpos), 2), np.float32)
    near = simplify(wpos, wnorm, blank, wtri, budget, preserve_parts=True)
    if len(near) > budget * 1.2:
        near = simplify(wpos, wnorm, blank, near, budget)
    used, remapped = np.unique(near.ravel(), return_inverse=True)
    npos, ntri = wpos[used].astype(np.float64), remapped.reshape(-1, 3)
    new_pos, new_norm, texel, new_tri, density, count = unwrap(npos, ntri, pixels)
    picture = paint(new_pos, new_tri, texel, source, pixels, 0.6 / density)
    print(f"rebake: {len(new_tri)} triangles, {count} charts, {density:.0f} texels a source unit")
    out = Image.fromarray((np.clip(picture, 0, 1) * 255 + 0.5).astype(np.uint8))
    return (
        new_pos.astype(np.float32),
        new_norm.astype(np.float32),
        (texel / pixels).astype(np.float32),
        new_tri,
        out,
    )
