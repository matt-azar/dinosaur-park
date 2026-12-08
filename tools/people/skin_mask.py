"""Bake a UV-space skin mask from a simplified, rigged character and its albedo."""
import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

# Exposed upper arm, lower leg, neckline and top of forehead, as fractions of height.
# The last bound keeps the crown of each hat or hairdo in the original material.
# Order matches the authored outfits in Person.TYPES.
CUTS = [
    (.70, 0, .80, .976), (.72, .34, .80, .940), (.68, 0, .80, 1.01),
    (.72, .36, .80, .945), (.73, .42, .80, .942), (.78, .37, .79, .929),
    (.75, 0, .805, .965), (.68, .35, .81, .976),
    (.61, .31, .745, .924), (.70, .39, .745, .965),
    (.50, 0, .82, .947), (.50, .31, .81, .965),
    (.71, 0, .80, .944), (.63, 0, .805, .930), (.51, 0, .82, .948),
    (.71, 0, .80, .939),
]


def smooth(lo, hi, x):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def bake(path, albedo, pos, uv, triangles, limb, slot):
    """R = coverage, G = local skin luminance relative to the source person's skin."""
    height, width = albedo.shape[:2]
    atlas_xy = uv * [width, height]
    # Interpolate anatomical regions separately so a triangle crossing a joint
    # cannot acquire the material of an unrelated limb by interpolating a joint ID.
    h = pos[:, 1].max()
    regions = np.column_stack((pos[:, 1] / h, pos[:, 0] / h,
                               (limb == 3) | (limb == 4), (limb == 1) | (limb == 2)))
    atlas = np.zeros((height, width, regions.shape[1]))
    valid = np.zeros((height, width), bool)
    for tri in np.asarray(triangles).reshape(-1, 3):
        points = atlas_xy[tri]
        lo = np.maximum(np.floor(points.min(0)).astype(int), 0)
        hi = np.minimum(np.ceil(points.max(0)).astype(int), [width, height])
        y, x = np.mgrid[lo[1]:hi[1], lo[0]:hi[0]]
        edges = (points[1:] - points[0]).T
        if abs(np.linalg.det(edges)) < 1e-6:
            continue
        ab = (np.stack((x + .5, y + .5), -1) - points[0]) @ np.linalg.inv(edges).T
        inside = (ab.min(-1) >= 0) & (ab.sum(-1) <= 1)
        atlas[y[inside], x[inside]] = regions[tri[0]] + ab[inside] @ (regions[tri[1:]] - regions[tri[0]])
        valid[y[inside], x[inside]] = True

    y, x, arm, leg = atlas.transpose(2, 0, 1)
    sleeve, hem, neck, forehead = CUTS[slot]
    rgb = albedo / 255.
    light = rgb @ [.2126, .7152, .0722]
    # Sample the exposed hand/forearm as a colour reference. A median over the
    # brighter half excludes watches, dark straps and ambient occlusion.
    warm = (rgb[:, :, 0] > rgb[:, :, 1]) & (rgb[:, :, 1] > rgb[:, :, 2])
    samples = valid & warm & (arm > .8) & (y < min(.54, sleeve)) & (light > .22)
    if not samples.any():
        raise ValueError(f"No exposed skin reference found for {path.name}")
    colors = rgb[samples & (light >= np.median(light[samples]))]
    reference = np.median(colors, axis=0)
    lum = reference @ [.2126, .7152, .0722]
    # Chroma separates skin from similarly bright hats, socks and clothing.
    chroma = rgb / np.maximum(rgb.sum(-1, keepdims=True), .01)
    dist = np.linalg.norm(chroma - reference / reference.sum(), axis=-1)
    skin_color = (1 - smooth(.040, .105, dist)) * smooth(.24, .58, light / lum)
    # Exposed neck tapers into the collar. Broad shoulders and hat brims can
    # share the skin's colour in khaki uniforms and straw hats.
    neck_edge = neck - .016 + .075 * smooth(.026, .080, abs(x))
    face = (1 - smooth(.064, .088, abs(x))) * smooth(neck_edge, neck_edge + .012, y) * (1 - smooth(forehead, forehead + .018, y))
    arms = smooth(.15, .75, arm) * (1 - smooth(sleeve, sleeve + .02, y))
    legs = smooth(.15, .75, leg) * smooth(.027, .052, y) * (1 - smooth(hem, hem + .025, y))
    coverage = np.maximum.reduce([face, arms, legs]) * skin_color
    shade = np.clip(light / lum / 1.55, 0, 1)
    # Dilate UV island edges before mipmapping. Store shading only on skin.
    near = distance_transform_edt(~valid, return_distances=False, return_indices=True)
    pixels = np.stack((coverage, shade * (coverage > .001), np.zeros_like(shade)), -1)
    Image.fromarray(np.rint(pixels[tuple(near)] * 255).astype(np.uint8)).save(path, optimize=True)
