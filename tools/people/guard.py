"""The security guard's uniform: the ranger's atlas with the shirt light blue
and the trousers and hat navy (tools/people: no new mesh)."""
import sys, numpy as np
from PIL import Image
root = sys.argv[1]
a = np.asarray(Image.open(root + '/ranger.jpg').convert('RGB')).astype(np.float32) / 255
skin = np.asarray(Image.open(root + '/ranger_skin.png').convert('RGB')).astype(np.float32)[..., 0] / 255
r, g, b = a[..., 0], a[..., 1], a[..., 2]
mx, mn = a.max(-1), a.min(-1)
lum = 0.3 * r + 0.59 * g + 0.11 * b
sat = (mx - mn) / np.maximum(mx, 1e-3)
# Skin-coloured pixels (warm, red well over green) stay, with the mask's own.
warm = np.clip((r - g) / np.maximum(mx, 1e-3) * 6 - 0.9, 0, 1) * np.clip(sat * 5 - 0.6, 0, 1)
keep = np.clip(np.maximum(skin, warm), 0, 1)
# Pale cloth (the shirt) goes light blue, the olive (trousers, hat) dark navy.
pale = np.clip((lum - 0.3) * 7, 0, 1)
shirt = np.stack([lum * 0.9, lum * 1.08, lum * 1.3], -1) * 1.1 + np.array([0.02, 0.05, 0.1])
dark = np.stack([lum * 0.5, lum * 0.6, lum * 0.95], -1) + np.array([0.02, 0.03, 0.06])
new = shirt * pale[..., None] + dark * (1 - pale[..., None])
out = a * keep[..., None] + new * (1 - keep[..., None])
Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8)).save(root + '/guard.jpg', quality=92)
