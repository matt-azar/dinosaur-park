import os, sys, numpy as np
from PIL import Image
WORK = os.environ.get('TREES_WORK', '/tmp/trees')
SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'textures')
stops = np.array([[0.0, 0x24, 0x4a, 0x3c], [0.35, 0x3f, 0x72, 0x4a], [0.65, 0x6d, 0x95, 0x45], [1.0, 0xb4, 0xc0, 0x6a]], float)
for n in sys.argv[1:]:
    im = np.asarray(Image.open(f'{WORK}/{n}_card.png').convert('RGBA')).astype(float)
    rgb, a = im[..., :3], im[..., 3:]
    lum = (rgb @ [0.3, 0.55, 0.15]) / 255
    lo, hi = np.percentile(lum[a[..., 0] > 128], [3, 97]); t = np.clip((lum - lo) / (hi - lo), 0, 1)
    grad = np.stack([np.interp(t, stops[:, 0], stops[:, k]) for k in (1, 2, 3)], -1)
    warm = np.clip((rgb[..., 0] - rgb[..., 1]) / 40 + 0.3, 0, 1)[..., None]   # keep ochre tips
    out = grad * (1 - 0.3 - 0.4 * warm) + rgb * (0.3 + 0.4 * warm)
    # Leaves must stay green for browsing and fading: g > max(r, b), except ochre accents.
    Image.fromarray(np.concatenate([out, a], -1).clip(0, 255).astype(np.uint8)).save(f'{WORK}/{n}_card.png')
    print(n, 'graded')
