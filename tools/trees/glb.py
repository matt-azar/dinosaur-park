"""Build single-material atlas GLBs from ez-tree geometry: leaf card left half, bark right half.

    glb.py GEO.json OUT_DIR fig=broadleaf_a podocarp=conifer_a ...

Writes, for each pair, OUT_DIR/<dst>.glb (full mesh), OUT_DIR/<dst>_mid.glb (the
mid detail level: a quarter of the leaf cards, grown to keep the crown's cover,
and the bark simplified), OUT_DIR/<dst>_low.glb (a tenth of the cards, bark to a
few dozen triangles) and OUT_DIR/<dst>.png (the shared atlas).

TEXCOORD_1 carries (sky, 1): `sky` is how much open sky a vertex sees through
the crown's leaves (1 on the outside, toward 0 deep inside), baked here so the
shader can shade the inside of a crown without a second pass. The 1 marks a
generated tree for the shader (old foliage.py trees have no TEXCOORD_1).
"""
import json, os, struct, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'environment'))
from simplify import simplify  # noqa: E402  (meshoptimizer, see tools/setup.sh --meshopt)

WORK = os.environ.get('TREES_WORK', '/tmp/trees')
SRC = os.path.join(HERE, 'textures')
LEAF = {'fig': 'broad', 'podocarp': 'needle', 'smallleaf': 'small', 'araucaria': 'needle'}
MID_KEEP = 4  # one leaf in four on the mid level
LOW_KEEP = 11  # and one in eleven on the low level


def padded(rgba):
    """Give every gap texel, and every magenta-tinged edge texel the key left, the
    color of the nearest clean leaf texel.

    The keyed cards keep black or magenta-tinged color in and around their gaps,
    which mipmaps average into distant leaves (lavender-gray crowns)."""
    a = np.array(rgba)
    rgb = a[..., :3].astype(int)
    tinged = rgb[..., 2] > rgb[..., 1]  # magenta spill: blue above green
    dirty = (a[..., 3] < 200) | tinged
    # Normalized blur of the clean texels: the gaps take the local leaf color.
    clean = (~dirty).astype(float)
    num = np.stack([gaussian_filter(rgb[..., k] * clean, 10) for k in range(3)], -1)
    den = gaussian_filter(clean, 10)[..., None]
    mean = rgb[~dirty].mean(0)
    fill = np.where(den > 1e-3, num / np.maximum(den, 1e-6), mean)
    a[..., :3] = np.where(dirty[..., None], fill.round().clip(0, 255), rgb).astype(np.uint8)
    return Image.fromarray(a)


def sky_light(P, leaf_quads, extent):
    """Open sky seen from each vertex through a voxel grid of leaf cover, 0..1."""
    lo = P.min(0) - 0.5; hi = P.max(0) + 0.5
    cell = extent / 26.0
    dims = np.maximum(1, np.ceil((hi - lo) / cell).astype(int))
    cover = np.zeros(dims, np.float32)
    centers = leaf_quads.mean(1)
    area = np.linalg.norm(np.cross(leaf_quads[:, 1] - leaf_quads[:, 0], leaf_quads[:, 3] - leaf_quads[:, 0]), axis=1)
    ijk = np.clip(((centers - lo) / cell).astype(int), 0, dims - 1)
    np.add.at(cover, tuple(ijk.T), area * 0.42 / cell ** 2)
    # Directions over the upper hemisphere and a little below the horizon, more toward the zenith.
    rng = np.random.default_rng(7)
    d = rng.normal(size=(40, 3)); d[:, 1] = np.abs(d[:, 1]) + 0.25
    d /= np.linalg.norm(d, axis=1, keepdims=True)
    w = 0.4 + d[:, 1]; w /= w.sum()
    steps = np.arange(1, int(np.ceil(np.linalg.norm(dims))) + 1) * cell
    sky = np.zeros(len(P), np.float32)
    for di, wi in zip(d, w):
        depth = np.zeros(len(P), np.float32)
        for s in steps:
            q = ((P + di * s - lo) / cell).astype(int)
            inside = np.all((q >= 0) & (q < dims), axis=1)
            if not inside.any():
                break
            depth[inside] += cover[tuple(q[inside].T)]
        sky += wi * np.exp(-1.1 * depth)
    # The outermost leaves count as fully open.
    return np.clip(sky / np.percentile(sky, 97), 0, 1)


def write_glb(path, dst, P, N, UV, UV2, I):
    blobs = [P.astype('<f4').tobytes(), N.astype('<f4').tobytes(), UV.astype('<f4').tobytes(), UV2.astype('<f4').tobytes(), I.astype('<u4').tobytes()]
    views, off = [], 0
    for bl in blobs:
        views.append({'buffer': 0, 'byteOffset': off, 'byteLength': len(bl)}); off += len(bl)
    buf = b''.join(blobs)
    j = {'asset': {'generator': 'Dinosaur Park', 'version': '2.0'}, 'buffers': [{'byteLength': len(buf)}], 'bufferViews': views,
         'accessors': [
            {'bufferView': 0, 'componentType': 5126, 'count': len(P), 'type': 'VEC3', 'min': P.min(0).tolist(), 'max': P.max(0).tolist()},
            {'bufferView': 1, 'componentType': 5126, 'count': len(P), 'type': 'VEC3'},
            {'bufferView': 2, 'componentType': 5126, 'count': len(P), 'type': 'VEC2'},
            {'bufferView': 3, 'componentType': 5126, 'count': len(P), 'type': 'VEC2'},
            {'bufferView': 4, 'componentType': 5125, 'count': len(I), 'type': 'SCALAR'}],
         'images': [{'uri': f'{dst}.png'}], 'samplers': [{'wrapS': 33071, 'wrapT': 33071}], 'textures': [{'sampler': 0, 'source': 0}],
         'materials': [{'alphaCutoff': 0.42, 'alphaMode': 'MASK', 'doubleSided': True, 'pbrMetallicRoughness': {'baseColorTexture': {'index': 0}, 'metallicFactor': 0.0, 'roughnessFactor': 0.86}}],
         'meshes': [{'name': dst, 'primitives': [{'attributes': {'POSITION': 0, 'NORMAL': 1, 'TEXCOORD_0': 2, 'TEXCOORD_1': 3}, 'indices': 4, 'material': 0, 'mode': 4}]}],
         'nodes': [{'mesh': 0}], 'scene': 0, 'scenes': [{'nodes': [0]}]}
    js = json.dumps(j, separators=(',', ':')).encode(); js += b' ' * (-len(js) % 4); buf += b'\0' * (-len(buf) % 4)
    out = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(buf)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(buf), 0x004E4942) + buf
    open(path, 'wb').write(out)


def parts(d, leaf):
    p = np.array(d['p'], np.float32).reshape(-1, 3); n = np.array(d['n'], np.float32).reshape(-1, 3)
    uv = np.array(d['uv'], np.float32).reshape(-1, 2)
    u = (0.004 if leaf else 0.504) + uv[:, 0] * 0.492; v = 0.004 + (1 - uv[:, 1]) * 0.992
    # Degenerate twig tips can leave zero normals. The game's loader wants unit length.
    length = np.linalg.norm(n, axis=1, keepdims=True)
    n = np.where(length > 1e-6, n / np.maximum(length, 1e-6), [0.0, 1.0, 0.0]).astype(np.float32)
    return p, n, np.stack([u, v], 1), np.array(d['i'], np.uint32).reshape(-1, 3)


def mid_leaves(p, n, uv, tri, keep, grow):
    """Keep every `keep`-th leaf (8 vertices: two crossed quads) and grow it about its center."""
    per = 8
    leaves = len(p) // per
    rng = np.random.default_rng(11)
    chosen = np.sort(rng.permutation(leaves)[: max(1, leaves // keep)])
    vid = (chosen[:, None] * per + np.arange(per)).ravel()
    q = p[vid].reshape(-1, per, 3)
    c = q.mean(1, keepdims=True)
    q = (c + (q - c) * grow).reshape(-1, 3)
    remap = np.full(len(p), -1, np.int64); remap[vid] = np.arange(len(vid))
    t = remap[tri]
    t = t[(t >= 0).all(1)]
    return q.astype(np.float32), n[vid], uv[vid], t.astype(np.uint32)


def main():
    geo = json.load(open(sys.argv[1])); outdir = sys.argv[2]
    mapping = dict(a.split('=') for a in sys.argv[3:])
    bark = np.asarray(Image.open(f'{SRC}/bark.jpg').convert('RGB').resize((512, 512), Image.LANCZOS)).astype(int)
    # Bark must never read as leaves (browsing and fade key off green): keep g below max(r, b).
    # The painting is a light gray-brown. Warm and darken it so the branches read as wood, not gray, from above.
    bark = bark * np.array([0.8, 0.68, 0.56])
    r, g, b = bark.transpose(2, 0, 1); g = np.minimum(g, np.maximum(r, b) - 2); bark = np.dstack([r, g, b]).clip(0, 255).astype(np.uint8)
    for src, dst in mapping.items():
        card = padded(Image.open(f'{WORK}/{LEAF[src]}_card.png').convert('RGBA').resize((512, 512), Image.LANCZOS))
        atlas = Image.new('RGBA', (1024, 512)); atlas.paste(card, (0, 0)); atlas.paste(Image.fromarray(bark).convert('RGBA'), (512, 0))
        atlas.save(f'{outdir}/{dst}.png', optimize=True)
        bp, bn, buv, bt = parts(geo[src]['bark'], False)
        lp, ln, luv, lt = parts(geo[src]['leaf'], True)
        allp = np.concatenate([bp, lp])
        extent = float(np.ptp(allp, axis=0).max())
        quads = lp.reshape(-1, 4, 3)
        sky = sky_light(allp, quads, extent)
        bs, ls = sky[: len(bp)], sky[len(bp):]
        # Mid level: fewer, larger leaf cards (the crown keeps its cover) and simpler bark.
        levels = [(f'{outdir}/{dst}.glb', [bp, lp], [bn, ln], [buv, luv], [bs, ls], [bt, lt])]
        # Mid and low levels: fewer, larger leaf cards (the crown keeps its cover) and simpler bark.
        for suffix, keep, grow, bark_share in (('_mid', MID_KEEP, 1.62, 6), ('_low', LOW_KEEP, 2.5, 24)):
            mp, mn, muv, mt = mid_leaves(lp, ln, luv, lt, keep, grow)
            mls = mid_leaves(np.column_stack([ls, ls, ls]).astype(np.float32), ln, luv, lt, keep, 1.0)[0][:, 0]
            sb = np.asarray(simplify(bp, bn, buv, bt, max(40, len(bt) // bark_share)), np.uint32).reshape(-1, 3)
            levels.append((f'{outdir}/{dst}{suffix}.glb', [bp, mp], [bn, mn], [buv, muv], [bs, mls], [sb, mt]))
        for path, P, N, UV, S, I in levels:
            base = len(P[0])
            Pc = np.concatenate(P); Nc = np.concatenate(N); UVc = np.concatenate(UV)
            UV2 = np.column_stack([np.concatenate(S), np.ones(len(Pc))]).astype(np.float32)
            Ic = np.concatenate([I[0].ravel(), I[1].ravel() + base]).astype(np.uint32)
            # Drop bark vertices the simplified mesh no longer uses.
            used = np.zeros(len(Pc), bool); used[Ic] = True
            remap = np.cumsum(used) - 1
            write_glb(path, dst, Pc[used], Nc[used], UVc[used], UV2[used], remap[Ic].astype(np.uint32))
            print(os.path.basename(path), 'from', src, int(used.sum()), 'verts', len(Ic) // 3, 'tris')


if __name__ == '__main__':
    main()
