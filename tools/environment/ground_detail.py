"""Tiled close-up ground detail textures (grass, dirt, rock, sand) from fal pictures.

Two steps, so the second runs offline from the saved pictures:

    uv run --with pillow --with numpy python -I tools/environment/ground_detail.py fetch [material ...]
    uv run --with pillow --with numpy python -I tools/environment/ground_detail.py build [--pick grass=a,...]

fetch: asks fal (nano-banana-2) for the candidates of each material and saves them as
RAW/<material>_<variant>.png with a line per request in RAW/requests.jsonl. A candidate
already saved is not asked again. The session's network adds the Authorization header
for queue.fal.run, or set FAL_KEY.

build: makes each picked candidate tileable at 1024 x 1024 and writes into
assets/environment/ground/:
    <material>.png    RGB = detail color multiplier / 2 (128 = x1.0), A = height (0..1)
    <material>_n.png  RGB = tangent-space normal * 0.5 + 0.5, A = 255
plus a 3 x 3 tiled preview sheet at PREVIEW. Normal convention (OpenGL): +X toward +u
(right in the image), +Y toward -v (up in the image, as PNG rows run top to bottom),
+Z out of the surface. See assets/environment/ground/README.md.
"""
import json
import os
import pathlib
import sys
import time
import urllib.request

import numpy as np
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / 'assets' / 'environment' / 'ground'
RAW = pathlib.Path(os.environ.get('GROUND_DETAIL_RAW', '/mnt/project-files/ground-detail/raw/'))
PREVIEW = RAW.parent / 'preview.png'
SIZE = 1024
MODEL = 'fal-ai/nano-banana-2'

COMMON = ('Seamless tileable square texture of {subject}, seen from directly above, perfectly flat and '
          'orthographic, no perspective, no horizon. Evenly lit with soft flat light, no cast shadows, no '
          'sun direction, no highlights, no vignetting, uniform brightness from corner to corner. The '
          'pattern fills the whole frame edge to edge, with no objects, no border, no text.')
PAINTED = (' Hand-painted game texture in a painterly natural-history-mural style: confident brushwork that '
           'follows the form, two to four values per material, soft rounded relief, no photographic noise '
           'or grain.')
PHOTO = ' Photographic texture scan, sharp, natural colors.'

SUBJECTS = {
    # v1 grass (candidates a-c, 2026-12-20 morning): read as big clover leaves and broad blades in game.
    'grass_v1': 'short tropical-island meadow turf: dense short grass blades and small clover-like leaves, '
                'a little brown soil showing between them',
    'grass': 'short natural meadow turf: a dense, even carpet of many fine, thin, short grass blades '
             'crossing in all directions, closely packed and evenly spread over the whole frame, very little '
             'soil showing. No clover, no round leaves, no flowers, no pebbles, no large shapes: every blade '
             'is small, the largest feature about one fortieth of the image width',
    'dirt': 'dry trampled bare earth path with scattered small pebbles and fine cracks',
    'rock': 'gray-tan weathered stone rock face with cracks, fissures and layered strata, like a cliff',
    'sand': 'pale fine beach sand with faint wind ripples and visible grains',
}
FINE = (' Fine, quiet painterly turf like the ground in a high-quality stylized game: many small thin brush '
        'strokes, low contrast, almost uniform value, only shades of green. No rows, no stripes, no streaks, '
        'no directional banding, no photographic noise or grain.')
# Variant -> style. Two painted (the art direction asks for painted surfaces), one photographic.
VARIANTS = {'a': PAINTED, 'b': PAINTED, 'c': PHOTO}
SEEDS = {'a': 11, 'b': 23, 'c': 37}
# Grass v2 (2026-12-20 evening): fine turf candidates d-g on nano-banana-2, h on FLUX for comparison.
# Variants a-c of grass keep the v1 subject so they stay reproducible.
GRASS_V2 = {'d': (MODEL, 41), 'e': (MODEL, 53), 'f': (MODEL, 67), 'g': (MODEL, 79),
            'h': ('fal-ai/flux-pro/v1.1-ultra', 41)}


def variants(material):
    return list(VARIANTS) + (list(GRASS_V2) if material == 'grass' else [])

# Which candidate each material uses, and the tile size in meters the README recommends.
PICK = {'grass': 'e', 'dirt': 'a', 'rock': 'a', 'sand': 'a'}
TILE_METERS = {'grass': 1.5, 'dirt': 2.0, 'rock': 4.0, 'sand': 2.0}
# Height: +1 keeps bright parts high (grass blades, sand ripple crests, rock faces above cracks).
HEIGHT_SIGN = {'grass': 1.0, 'dirt': 1.0, 'rock': 1.0, 'sand': 1.0}
# Normal strength: slope scale applied to the 0..1 height per pixel (Sobel units).
NORMAL_STRENGTH = {'grass': 1.5, 'dirt': 5.0, 'rock': 7.0, 'sand': 3.5}
# High-pass blur (sigma, px) for color and height. Grass removes broad variation more strongly
# (1/16 tile) so no patch or row pattern survives tiling.
COLOR_HIGHPASS = {'grass': SIZE / 16, 'dirt': SIZE / 6, 'rock': SIZE / 6, 'sand': SIZE / 6}
HEIGHT_HIGHPASS = {'grass': SIZE / 16, 'dirt': SIZE / 8, 'rock': SIZE / 8, 'sand': SIZE / 8}
# Share of the picture's chroma kept in the multiplier (grass: pure luminance, the game recolors it).
CHROMA = {'grass': 0.0, 'dirt': 0.4, 'rock': 0.4, 'sand': 0.4}
# Colors the preview multiplies the detail onto (sRGB, from the palette's ground swatches).
PREVIEW_BASE = {'grass': '#6d8f45', 'dirt': '#8f6e4e', 'rock': '#a39a88', 'sand': '#d8c49a'}

HEADERS = {'Content-Type': 'application/json'}
if os.environ.get('FAL_KEY'):
    HEADERS['Authorization'] = 'Key ' + os.environ['FAL_KEY']
else:
    HEADERS['Authorization'] = 'Key x'  # the proxy replaces it


# ---------------------------------------------------------------- fetch

def call(url, body=None):
    if not url.startswith('https://queue.fal.run/'):
        raise ValueError('unexpected queue URL')
    req = urllib.request.Request(url, data=json.dumps(body).encode() if body is not None else None,
                                 headers=HEADERS, method='POST' if body is not None else 'GET')
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.loads(r.read())


def request_body(material, variant):
    """(model, body) for a candidate."""
    if material == 'grass' and variant in GRASS_V2:
        model, seed = GRASS_V2[variant]
        prompt = COMMON.format(subject=SUBJECTS['grass']) + FINE
        if model != MODEL:
            return model, {'prompt': prompt, 'aspect_ratio': '1:1', 'num_images': 1, 'output_format': 'png',
                           'raw': False, 'seed': seed, 'enable_safety_checker': True}
        return model, {'prompt': prompt, 'aspect_ratio': '1:1', 'num_images': 1, 'output_format': 'png',
                       'resolution': '2K', 'seed': seed}
    subject = SUBJECTS['grass_v1' if material == 'grass' else material]
    return MODEL, {'prompt': COMMON.format(subject=subject) + VARIANTS[variant],
                   'aspect_ratio': '1:1', 'num_images': 1, 'output_format': 'png', 'resolution': '2K',
                   'seed': SEEDS[variant]}


def log(entry):
    RAW.mkdir(parents=True, exist_ok=True)
    with open(RAW / 'requests.jsonl', 'a') as f:
        f.write(json.dumps(entry, sort_keys=True) + '\n')


def fetch_one(material, variant):
    path = RAW / f'{material}_{variant}.png'
    if path.exists():
        return f'{path.name} kept'
    model, body = request_body(material, variant)
    queue = call('https://queue.fal.run/' + model, body)
    log({'event': 'submit', 'material': material, 'variant': variant, 'model': model, 'body': body,
         'request_id': queue.get('request_id'), 'date': time.strftime('%Y-%m-%d %H:%M:%S')})
    deadline = time.monotonic() + 600
    while True:
        time.sleep(4)
        status = call(queue['status_url'])
        if status['status'] == 'COMPLETED':
            break
        if status['status'] not in ('IN_QUEUE', 'IN_PROGRESS') or time.monotonic() > deadline:
            raise RuntimeError(f'{material}_{variant}: {status}')
    out = call(queue['response_url'])
    url = out['images'][0]['url']
    tmp = path.with_suffix('.part')
    urllib.request.urlretrieve(url, tmp)
    Image.open(tmp).verify()
    tmp.replace(path)
    log({'event': 'result', 'material': material, 'variant': variant, 'request_id': queue.get('request_id'),
         'url': url, 'description': out.get('description', '')})
    return f'{path.name} saved'


def fetch(materials):
    from concurrent.futures import ThreadPoolExecutor
    jobs = [(m, v) for m in materials for v in variants(m)]
    with ThreadPoolExecutor(6) as pool:
        for line in pool.map(lambda j: fetch_one(*j), jobs):
            print(line)


# ---------------------------------------------------------------- image helpers

def blur(a, sigma):
    """Gaussian blur with wraparound (the image tiles), separable, through the FFT."""
    h, w = a.shape[:2]
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    kernel = np.exp(-2 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    if a.ndim == 3:
        kernel = kernel[..., None]
    return np.real(np.fft.ifft2(np.fft.fft2(a, axes=(0, 1)) * kernel, axes=(0, 1)))


def srgb_to_lin(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin_to_srgb(c):
    c = np.clip(c, 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


MARGIN = 256  # extra rows and columns past the tile, laid over its start to close the wrap


def _seam(err):
    """Cheapest left-to-right path through err (rows x cols), at most one row a column."""
    rows, cols = err.shape
    big = 1e18
    cost = err[:, 0].copy()
    back = np.zeros((cols, rows), dtype=np.int8)
    for c in range(1, cols):
        up = np.concatenate([[big], cost[:-1]])
        down = np.concatenate([cost[1:], [big]])
        stack = np.stack([up, cost, down])
        choice = stack.argmin(0)
        cost = stack.min(0) + err[:, c]
        back[c] = choice - 1
    path = np.zeros(cols, dtype=np.int64)
    path[-1] = int(cost.argmin())
    for c in range(cols - 1, 0, -1):
        path[c - 1] = path[c] + back[c, path[c]]
    return path


def _join_rows(img):
    """Close the top-bottom wrap of img (T + MARGIN rows) into a tile of T rows.

    The rows past the tile continue naturally from its last row, so they are laid over its
    first rows above the cheapest cut through the overlap where the two agree (image
    quilting), feathered by a few pixels. Nothing is mirrored or repeated.
    """
    t = img.shape[0] - MARGIN
    extra, head = img[t:], img[:MARGIN]
    diff = blur(((extra - head) ** 2).sum(axis=2), 2.0)
    # Keep the cut off the overlap's ends so both sides fade in.
    ramp = np.minimum(np.arange(MARGIN), MARGIN - 1 - np.arange(MARGIN))
    diff = diff + (ramp < 24)[:, None] * 1e3
    path = _seam(diff)
    rows = np.arange(MARGIN)[:, None]
    feather = 5.0
    w_extra = np.clip(0.5 - (rows - path[None, :]) / (2 * feather), 0, 1)[..., None]
    out = img[:t].copy()
    out[:MARGIN] = extra * w_extra + head * (1 - w_extra)
    return out


def make_tileable(img):
    """(SIZE + MARGIN)^2 picture -> SIZE^2 tile: rows, then columns (the transposed rows)."""
    img = _join_rows(img)
    img = _join_rows(img.transpose(1, 0, 2)).transpose(1, 0, 2)
    return img


def load(material, variant):
    im = Image.open(RAW / f'{material}_{variant}.png').convert('RGB')
    w, h = im.size
    s = min(w, h)
    im = im.crop(((w - s) // 2, (h - s) // 2, (w - s) // 2 + s, (h - s) // 2 + s))
    im = im.resize((SIZE + MARGIN, SIZE + MARGIN), Image.LANCZOS)
    return np.asarray(im, dtype=np.float64) / 255.0


# ---------------------------------------------------------------- build

def build_one(material, variant):
    lin = make_tileable(srgb_to_lin(load(material, variant)))
    lin = np.clip(lin, 1e-4, None)

    # Detail color: the picture over its own broad variation.
    broad = blur(lin, COLOR_HIGHPASS[material])
    mult = lin / np.maximum(broad, 1e-4)
    gray = mult.mean(axis=2, keepdims=True)
    if CHROMA[material] == 0.0:  # pure luminance ratio
        lum_c = (lin * np.array([0.2126, 0.7152, 0.0722])).sum(axis=2, keepdims=True)
        gray = lum_c / np.maximum(blur(lum_c, COLOR_HIGHPASS[material]), 1e-4)
    mult = gray + (mult - gray) * CHROMA[material]
    mult = np.clip(mult, 0.6, 1.6)

    # Height: luminance, high-passed, lightly blurred, normalized to 0..1 around 0.5.
    lum = (lin * np.array([0.2126, 0.7152, 0.0722])).sum(axis=2)
    lum = np.log(np.maximum(lum, 1e-4))  # contrast in ratios, so dark soil and bright blades weigh alike
    h = (lum - blur(lum, HEIGHT_HIGHPASS[material])) * HEIGHT_SIGN[material]
    h = blur(h, 1.2)
    h = h - h.mean()
    lo, hi = np.percentile(h, 0.5), np.percentile(h, 99.5)
    scale = 0.5 / max(-lo, hi)
    height = np.clip(h * scale + 0.5, 0, 1)

    # Normal from the height (Sobel, wrapping). +X = +u (right), +Y = -v (up in the image).
    def sh(a, dy, dx):
        return np.roll(a, (dy, dx), axis=(0, 1))
    hx = ((sh(height, 1, -1) + 2 * sh(height, 0, -1) + sh(height, -1, -1))
          - (sh(height, 1, 1) + 2 * sh(height, 0, 1) + sh(height, -1, 1))) / 8  # h(x+1) - h(x-1) ... sign below
    # np.roll(a, -1, axis=1)[x] = a[x+1], so the first group is the +x side.
    hy = ((sh(height, -1, -1) + 2 * sh(height, -1, 0) + sh(height, -1, 1))
          - (sh(height, 1, -1) + 2 * sh(height, 1, 0) + sh(height, 1, 1))) / 8  # d h / d row (down)
    k = NORMAL_STRENGTH[material]
    dhdu = hx * k          # slope toward +x
    dhdv_up = -hy * k      # slope toward the top of the image
    n = np.stack([-dhdu, -dhdv_up, np.ones_like(height)], axis=2)
    n /= np.linalg.norm(n, axis=2, keepdims=True)

    OUT.mkdir(parents=True, exist_ok=True)
    rgba = np.concatenate([np.clip(np.round(mult / 2 * 255), 0, 255),
                           np.round(height * 255)[..., None]], axis=2).astype(np.uint8)
    Image.fromarray(rgba, 'RGBA').save(OUT / f'{material}.png', optimize=True)
    nrm = np.concatenate([np.round((n * 0.5 + 0.5) * 255),
                          np.full(height.shape + (1,), 255.0)], axis=2).astype(np.uint8)
    Image.fromarray(nrm, 'RGBA').save(OUT / f'{material}_n.png', optimize=True)
    slope = np.degrees(np.arccos(n[..., 2]))
    print(f'{material} ({variant}): mult {mult.min():.2f}..{mult.max():.2f} mean {mult.mean():.2f}, '
          f'height mean {height.mean():.2f}, slope mean {slope.mean():.1f} deg p95 {np.percentile(slope, 95):.1f}')
    return mult, height, n


def preview(results):
    tiles = 3
    cell = 384  # each texture drawn 3 x 3 at 128 px a tile per row block... scaled down
    rows = []
    for material, (mult, height, n) in results.items():
        base = np.array([int(PREVIEW_BASE[material][i:i + 2], 16) for i in (1, 3, 5)]) / 255.0
        color = lin_to_srgb(srgb_to_lin(base) * mult)
        # Light the color by the normal from the upper left, softly, to show the relief.
        light = np.array([-0.4, 0.4, 0.82])
        light /= np.linalg.norm(light)
        shade = 0.75 + 0.25 * np.clip((n * light).sum(2), 0, 1)[..., None] / light[2]
        lit = lin_to_srgb(srgb_to_lin(base) * mult * shade)
        panels = []
        for a in (color, lit, np.repeat(height[..., None], 3, 2)):
            tiled = np.tile(a, (tiles, tiles, 1))
            im = Image.fromarray((np.clip(tiled, 0, 1) * 255).astype(np.uint8)).resize((cell * 2, cell * 2), Image.LANCZOS)
            panels.append(np.asarray(im))
        rows.append(np.concatenate(panels, axis=1))
    sheet = np.concatenate(rows, axis=0)
    Image.fromarray(sheet).save(PREVIEW)
    print('preview', PREVIEW)


def candidates_sheet(material):
    """All candidates of a material side by side, raw and 2 x 2 tiled after make_tileable."""
    ims = []
    for v in variants(material):
        p = RAW / f'{material}_{v}.png'
        if not p.exists():
            continue
        src = load(material, v)[:SIZE, :SIZE]
        t = lin_to_srgb(make_tileable(srgb_to_lin(load(material, v))))
        tiled = np.tile(t, (2, 2, 1))
        a = Image.fromarray((src * 255).astype(np.uint8)).resize((512, 512))
        b = Image.fromarray((np.clip(tiled, 0, 1) * 255).astype(np.uint8)).resize((512, 512))
        ims.append(np.concatenate([np.asarray(a), np.asarray(b)], axis=0))
    out = RAW.parent / f'candidates_{material}.png'
    Image.fromarray(np.concatenate(ims, axis=1)).save(out)
    print('candidates', out)


def main(argv):
    if not argv or argv[0] not in ('fetch', 'build', 'candidates'):
        sys.exit(__doc__)
    cmd, rest = argv[0], argv[1:]
    pick = dict(PICK)
    materials = []
    for arg in rest:
        if arg.startswith('--pick='):
            for kv in arg[7:].split(','):
                k, v = kv.split('=')
                pick[k] = v
        else:
            materials.append(arg)
    materials = materials or list(PICK)
    if cmd == 'fetch':
        fetch(materials)
    elif cmd == 'candidates':
        for m in materials:
            candidates_sheet(m)
    else:
        results = {m: build_one(m, pick[m]) for m in materials}
        if len(results) == len(PICK):
            preview(results)


if __name__ == '__main__':
    main(sys.argv[1:])
