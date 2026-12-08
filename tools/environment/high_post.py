"""Build the modular high-containment post from its generated reference image."""

import json
from math import cos, sin, pi

import numpy as np
from PIL import Image
from simplify import simplify


def crop_reference(path):
    rgb = np.asarray(Image.open(path).convert("RGB"))
    y, x = np.where(rgb.max(2) < 196)
    return rgb[y.min() : y.max() + 1, x.min() : x.max() + 1].copy()


class Model:
    def __init__(self):
        self.rows, self.index = [], []

    def face(self, points, uv, outward):
        p = np.array(points)
        n = np.cross(p[1] - p[0], p[2] - p[0])
        length = np.linalg.norm(n)
        if length < 1e-10:
            return
        n /= length
        reverse = np.dot(n, outward) >= 0
        if not reverse:
            n = -n
        offset = len(self.rows)
        self.rows.extend([*v, *n, *t] for v, t in zip(p, uv))
        for k in range(1, len(p) - 1):
            self.index.extend(offset + i for i in ([0, k + 1, k] if reverse else [0, k, k + 1]))

    def box(self, center, size, patch, angle=0):
        cx, cy, cz = center
        dx, dy, dz = np.array(size) / 2
        for axis in range(3):
            for sign in (-1, 1):
                a, b = (axis + 1) % 3, (axis + 2) % 3
                points = []
                for u, v in [(-1, 1), (1, 1), (1, -1), (-1, -1)]:
                    q = np.zeros(3)
                    q[[axis, a, b]] = [sign, u, v]
                    x, y, z = q * [dx, dy, dz]
                    points.append(
                        [cx + x, cy + y * cos(angle) - z * sin(angle), cz + y * sin(angle) + z * cos(angle)]
                    )
                self.face(points, patch, np.array(points).mean(0) - center)

    def lathe(self, rings, segments=20, phase=0):
        # A ring is (world y, radius, image row, image centre x, half width).
        for (y0, r0, t0, c0, w0), (y1, r1, t1, c1, w1) in zip(rings, rings[1:]):
            for k in range(segments):
                a, b = (k + phase) * 2 * pi / segments, (k + 1 + phase) * 2 * pi / segments
                p = [
                    [r * sin(t), y, r * cos(t)]
                    for y, r, t in [(y0, r0, a), (y0, r0, b), (y1, r1, b), (y1, r1, a)]
                ]
                tex = [
                    [c + w * sin(t) * 0.95, v]
                    for c, w, t, v in [(c0, w0, a, t0), (c0, w0, b, t0), (c1, w1, b, t1), (c1, w1, a, t1)]
                ]
                self.face(p, tex, [sin((a + b) / 2), -(r1 - r0) / max(y1 - y0, 0.001), cos((a + b) / 2)])


def rect(x0, y0, x1, y1):
    return [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]


def build_post(stage, slot, budget):
    """Fit the braced steel column to its reference and map the photograph around it."""
    model = Model()
    # World height, radius, and corresponding row in the cropped reference.
    profile = [
        (0, 0.49, 0.98),
        (0.045, 0.49, 0.95),
        (0.055, 0.40, 0.94),
        (0.15, 0.33, 0.85),
        (0.16, 0.25, 0.84),
        (0.18, 0.26, 0.82),
        (0.20, 0.21, 0.80),
        (0.84, 0.21, 0.16),
        (0.86, 0.23, 0.14),
        (0.96, 0.23, 0.04),
        (1, 0.16, 0.012),
    ]
    model.lathe([(y, r, t, 0.50, r * 0.88) for y, r, t in profile], 8, 0.5)
    for k in range(8):
        a, b = (k + 0.5) * pi / 4, (k + 1.5) * pi / 4
        offsets = [(0, 0), (sin(a), cos(a)), (sin(b), cos(b))]
        model.face(
            [[x * 0.16, 1, z * 0.16] for x, z in offsets],
            [[0.5 + x * 0.33, 0.075 + z * 0.046] for x, z in offsets],
            [0, 1, 0],
        )
    for x in [-0.155, 0.155]:
        model.box([x, 0.52, 0.095], [0.035, 0.91, 0.12], rect(0.44, 0.23, 0.50, 0.70))
    for y in [0.19, 0.44, 0.70, 0.87]:
        model.box([0, y, 0.17], [0.43, 0.018, 0.20], rect(0.39, 0.39, 0.59, 0.42))
    vertices = np.array(model.rows)
    positions, normals, uv = vertices[:, :3], vertices[:, 3:6], vertices[:, 6:]
    positions -= [
        np.mean([positions[:, 0].max(), positions[:, 0].min()]),
        positions[:, 1].min(),
        np.mean([positions[:, 2].min(), positions[:, 2].max()]),
    ]
    extent = np.ptp(positions, axis=0)
    positions /= extent
    normals *= extent
    normals /= np.linalg.norm(normals, axis=1, keepdims=True)
    uv[:] = (uv * 255 + 4.5 + np.array([slot % 4, slot // 4]) * 264) / 1056
    pixels = crop_reference(stage / "refs" / "high_post.jpg")
    Image.fromarray(pixels).resize((256, 256), Image.Resampling.LANCZOS).save(
        stage / "high_post.jpg", quality=94
    )
    far = simplify(positions, normals, uv, np.array(model.index), budget)
    data = {
        "vertices": vertices.round(6).tolist(),
        "indices": model.index,
        "texture": "furniture",
        "tree": False,
        "lod": far.ravel().tolist(),
        "error": 0.055,
    }
    (stage / "high_post.json").write_text(json.dumps(data, separators=(",", ":")))
