"""Give a bound dinosaur eyes with a pupil: two small domes set in the sockets.

fal paints an eye with a dozen texels at the size the game keeps, and on some
models leaves the socket empty. rig.py runs this step before mouth.py, on a
mesh centered at the hips. Each eye is a shallow dome with its own patch of
the texture, carried whole by the head bone.
"""

import numpy as np
from PIL import Image

# (z, y) of the pupil in meters on the installed model, hips at z = 0, the
# dome's radius, and the iris.
EYES = {
    "tyrannosaur": dict(at=(3.747, 3.815), radius=0.062, iris=(196, 122, 38)),
    "ceratopsian": dict(at=(3.753, 2.497), radius=0.052, iris=(134, 82, 36)),
    "sauropod": dict(at=(8.823, 11.09), radius=0.088, iris=(92, 58, 34)),
}
PATCH = 64  # texels a side
RINGS, AROUND = 4, 16


def picture(iris):
    """Looking straight at the eye: lid shadow, iris, pupil, a soft sky glint."""
    c = (np.arange(PATCH) + 0.5) / PATCH * 2 - 1
    x, y = np.meshgrid(c, c)
    r = np.hypot(x, y)
    step = lambda lo, hi, t: np.clip((t - lo) / (hi - lo), 0, 1)[..., None]
    iris = np.array(iris, float)
    spokes = 1 + 0.10 * np.sin(np.arctan2(y, x) * 14)[..., None] * step(0.3, 0.5, r)
    out = iris * (1.18 - 0.42 * step(0.36, 0.80, r)) * spokes
    dark = np.array((20, 15, 12.0))
    out += (dark - out) * step(0.72, 0.90, r)  # rim
    out += (dark * 0.7 - out) * (1 - step(0.44, 0.52, r))  # pupil
    glint = 1 - step(0.06, 0.15, np.hypot(x + 0.26, y + 0.34))
    out += (np.array((226, 228, 222.0)) - out) * glint * 0.85
    return np.uint8(np.clip(out, 0, 255))


def patch(uv, faces, textures, iris):
    """Paint the eye where no triangle looks. Returns its center and half width in UV."""
    import rig
    from scipy.ndimage import distance_transform_cdt

    size = textures["albedo"].size[0]
    owner, _ = rig.raster(uv, faces.ravel(), size)
    free = np.pad(owner < 0, 1)[1:-1, 1:-1]
    free[[0, -1]] = free[:, [0, -1]] = False
    room = distance_transform_cdt(free, "chessboard")
    y, x = np.unravel_index(room.argmax(), room.shape)
    side = min(PATCH, 2 * (int(room[y, x]) - 2))
    if side < 24:
        raise SystemExit(f"no room in the texture for the eyes ({room[y, x]} texels)")
    half = side // 2
    eye = Image.fromarray(picture(iris)).resize((2 * half, 2 * half), Image.Resampling.LANCZOS)
    textures["albedo"].paste(eye, (int(x) - half, int(y) - half))
    textures["normal"].paste((128, 128, 255), (int(x) - half, int(y) - half, int(x) + half, int(y) + half))
    textures["orm"].paste((255, 60, 0), (int(x) - half, int(y) - half, int(x) + half, int(y) + half))
    print(f"    eyes: {2 * half} texels")
    return np.array((x, y)) / size, (half - 1.5) / size


def add_eyes(model, names, v, normals, uv, faces, ids, weights, textures, marks):
    spec = EYES.get(model)
    if spec is None or marks.get("eyes"):
        return v, normals, uv, faces, ids, weights
    middle, half = patch(uv, faces, textures, spec["iris"])
    radius = spec["radius"]
    z, y = spec["at"]
    # Four different bones: a repeated one would lose its weight when unpacked.
    head = [names.index(n) for n in ("head", "jaw", "neck2", "neck1")]
    parts = [(v, normals, uv, faces)]
    count = len(v)
    centerline = np.median(v[np.abs(v[:, 2] - z) < 0.3 * radius + 0.05][:, 0])
    for side in (-1, 1):
        near = (np.hypot(v[:, 2] - z, v[:, 1] - y) < 1.6 * radius) & (side * (v[:, 0] - centerline) > 0) & (side * normals[:, 0] > 0.2)
        if near.sum() < 5:
            raise SystemExit(f"{model}: no skin at the eye")
        # The plane of the socket: its lids, not the wrinkles inside it.
        p = v[near]
        outer = p[side * p[:, 0] >= np.median(side * p[:, 0])]
        axis = normals[near].mean(0)
        axis /= np.linalg.norm(axis)
        up = np.array([0, 1.0, 0]) - axis * axis[1]
        up /= np.linalg.norm(up)
        right = np.cross(up, axis)
        at = np.array([outer[:, 0].mean(), y, z])
        # Slide along x until the disc lies in the lids' plane.
        at[0] = np.median(p[:, 0] + ((p - at)[:, 1] * axis[1] + (p - at)[:, 2] * axis[2]) / axis[0])
        pts, nrm, tex = [at + axis * 0.42 * radius], [axis], [middle]
        for ring in range(1, RINGS + 1):
            t = ring / RINGS
            for k in range(AROUND):
                a = 2 * np.pi * k / AROUND
                flat = right * np.cos(a) + up * np.sin(a)
                pts.append(at + radius * t * flat + axis * radius * (0.42 * np.sqrt(1 - 0.92 * t * t) - 0.12 * t**4))
                n = axis * np.sqrt(1 - 0.55 * t * t) + flat * t * 0.74
                nrm.append(n / np.linalg.norm(n))
                # Both glints sit toward the sky and the nose.
                tex.append(middle + half * t * np.array([-side * -np.cos(a), -np.sin(a)]) )
        tris = [(0, 1 + k, 1 + (k + 1) % AROUND) for k in range(AROUND)]
        for ring in range(RINGS - 1):
            a, b = 1 + ring * AROUND, 1 + (ring + 1) * AROUND
            for k in range(AROUND):
                n = (k + 1) % AROUND
                tris += [(a + k, b + k, b + n), (a + k, b + n, a + n)]
        parts.append((np.array(pts), np.array(nrm), np.array(tex), np.array(tris) + count))
        count += len(pts)
    first = len(v)
    v, normals, uv, faces = (np.concatenate(column) for column in zip(*parts))
    more = count - first
    ids = np.concatenate([ids, np.tile(np.array(head, ids.dtype), (more, 1))])
    weights = np.concatenate([weights, np.tile((1.0, 0, 0, 0), (more, 1))])
    marks["eyes"] = first
    return v.astype(np.float32), normals.astype(np.float32), uv.astype(np.float32), faces, ids, weights
