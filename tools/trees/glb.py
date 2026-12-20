"""Build single-material atlas GLBs from ez-tree geometry: leaf card left half, bark right half."""
import json, os, struct, sys, numpy as np
from PIL import Image
WORK = os.environ.get('TREES_WORK', '/tmp/trees')
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'textures')
geo = json.load(open(sys.argv[1])); outdir = sys.argv[2]; mapping = dict(a.split('=') for a in sys.argv[3:])
LEAF = {'fig': 'broad', 'podocarp': 'needle', 'smallleaf': 'small'}
bark = np.asarray(Image.open(f'{SRC}/bark.jpg').convert('RGB').resize((512, 512), Image.LANCZOS)).astype(int)
# Bark must never read as leaves (browsing and fade key off green): keep g below max(r, b).
r, g, b = bark.transpose(2, 0, 1); g = np.minimum(g, np.maximum(r, b) - 2); bark = np.dstack([r, g, b]).clip(0, 255).astype(np.uint8)
for src, dst in mapping.items():
    card = Image.open(f'{WORK}/{LEAF[src]}_card.png').convert('RGBA').resize((512, 512), Image.LANCZOS)
    atlas = Image.new('RGBA', (1024, 512)); atlas.paste(card, (0, 0)); atlas.paste(Image.fromarray(bark).convert('RGBA'), (512, 0))
    atlas.save(f'{outdir}/{dst}.png', optimize=True)
    P, N, UV, I = [], [], [], []
    for part in ('bark', 'leaf'):
        d = geo[src][part]
        p = np.array(d['p'], np.float32).reshape(-1, 3); n = np.array(d['n'], np.float32).reshape(-1, 3)
        uv = np.array(d['uv'], np.float32).reshape(-1, 2)
        if part == 'leaf':
            u = 0.004 + uv[:, 0] * 0.492; v = 0.004 + (1 - uv[:, 1]) * 0.992
        else:
            u = 0.504 + uv[:, 0] * 0.492; v = 0.004 + (1 - uv[:, 1]) * 0.992
        base = sum(len(x) for x in P)
        P.append(p); N.append(n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)); UV.append(np.stack([u, v], 1))
        I.append(np.array(d['i'], np.uint32) + base)
    P, N, UV, I = (np.concatenate(x) for x in (P, N, UV, I))
    blobs = [P.astype('<f4').tobytes(), N.astype('<f4').tobytes(), UV.astype('<f4').tobytes(), I.astype('<u4').tobytes()]
    views, off = [], 0
    for bl in blobs: views.append({'buffer': 0, 'byteOffset': off, 'byteLength': len(bl)}); off += len(bl); 
    buf = b''.join(blobs)
    j = {'asset': {'generator': 'Dinosaur Park', 'version': '2.0'}, 'buffers': [{'byteLength': len(buf)}], 'bufferViews': views,
         'accessors': [
            {'bufferView': 0, 'componentType': 5126, 'count': len(P), 'type': 'VEC3', 'min': P.min(0).tolist(), 'max': P.max(0).tolist()},
            {'bufferView': 1, 'componentType': 5126, 'count': len(P), 'type': 'VEC3'},
            {'bufferView': 2, 'componentType': 5126, 'count': len(P), 'type': 'VEC2'},
            {'bufferView': 3, 'componentType': 5125, 'count': len(I), 'type': 'SCALAR'}],
         'images': [{'uri': f'{dst}.png'}], 'samplers': [{'wrapS': 33071, 'wrapT': 33071}], 'textures': [{'sampler': 0, 'source': 0}],
         'materials': [{'alphaCutoff': 0.42, 'alphaMode': 'MASK', 'doubleSided': True, 'pbrMetallicRoughness': {'baseColorTexture': {'index': 0}, 'metallicFactor': 0.0, 'roughnessFactor': 0.86}}],
         'meshes': [{'name': dst, 'primitives': [{'attributes': {'POSITION': 0, 'NORMAL': 1, 'TEXCOORD_0': 2}, 'indices': 3, 'material': 0, 'mode': 4}]}],
         'nodes': [{'mesh': 0}], 'scene': 0, 'scenes': [{'nodes': [0]}]}
    js = json.dumps(j, separators=(',', ':')).encode(); js += b' ' * (-len(js) % 4); buf += b'\0' * (-len(buf) % 4)
    out = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(buf)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(buf), 0x004E4942) + buf
    open(f'{outdir}/{dst}.glb', 'wb').write(out)
    print(dst, 'from', src, len(P), 'verts', len(I) // 3, 'tris')
