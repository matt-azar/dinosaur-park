"""The owner's wilderness clothes in a nature reserve: the ranger's atlas with
the shirt a dark olive field shirt and the trousers and hat a worn brown canvas
(tools/people: no new mesh). Run from the repository: python
tools/people/survival.py assets/people"""
import sys, numpy as np
from PIL import Image
root = sys.argv[1]
a = np.asarray(Image.open(root + '/ranger.jpg').convert('RGB')).astype(np.float32) / 255
skin = np.asarray(Image.open(root + '/ranger_skin.png').convert('RGB')).astype(np.float32)[..., 0] / 255
r, g, b = a[..., 0], a[..., 1], a[..., 2]
mx, mn = a.max(-1), a.min(-1)
lum = 0.3 * r + 0.59 * g + 0.11 * b
sat = (mx - mn) / np.maximum(mx, 1e-3)
# Skin-colored pixels (warm, red well over green) stay, with the mask's own.
warm = np.clip((r - g) / np.maximum(mx, 1e-3) * 6 - 0.9, 0, 1) * np.clip(sat * 5 - 0.6, 0, 1)
keep = np.clip(np.maximum(skin, warm), 0, 1)
# Pale cloth (the shirt) goes dark olive, the rest (trousers, hat) brown canvas.
pale = np.clip((lum - 0.3) * 7, 0, 1)
shirt = np.stack([lum * 0.62, lum * 0.68, lum * 0.42], -1) + np.array([0.02, 0.03, 0.0])
canvas = np.stack([lum * 1.05, lum * 0.82, lum * 0.58], -1) + np.array([0.06, 0.04, 0.02])
new = shirt * pale[..., None] + canvas * (1 - pale[..., None])
out = a * keep[..., None] + new * (1 - keep[..., None])
Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8)).save(root + '/survival.jpg', quality=92)
