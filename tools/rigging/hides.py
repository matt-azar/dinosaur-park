"""Bake flank markings from the original installed albedos. See docs/models.md."""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt

import rig


def rise(x, start, end):
    t = np.clip((x - start) / (end - start), 0, 1)
    return t * t * (3 - 2 * t)


def edmontosaurus(z, y):
    # Follow the tail tendons, crest the thigh and dip toward the shoulder.
    path = np.interp(z, [-5, -3, -1, 0, 1.6, 2.3, 3], [1.91, 2.32, 2.6, 2.79, 2.37, 2.29, 2.55])
    width = np.interp(z, [-5, -1, 0, 1, 2.7], [.24, .74, 1.25, .97, .53])
    h = (y - path) / width + .025 * np.sin(7 * z)
    fade = rise(z, -5, -3) * rise(-z, -3.14, -2.45)
    mantle = rise(h, -.34, .14)
    stripe = rise(.10 - abs(h), -.06, .045)
    # A broken second row of warm flecks below the long cream stripe.
    flecks = rise(np.cos(10 * z + 2 * h) - 72 * (h + .22) ** 2, -.24, .46)
    return fade[:, None] * (mantle[:, None] * [-27, -19, -9]
                            + stripe[:, None] * [63, 47, 25]
                            + flecks[:, None] * [43, 25, 7])


def allosaurus(z, y):
    # Bars narrow and turn back as they wrap down the thigh and rib cage.
    back = np.interp(z, [-5, -3, -1.8, 0, 2.1], [2.32, 2.57, 2.5, 2.86, 2.77])
    depth = np.maximum(back - y, 0)
    bars = np.zeros_like(z)
    cores = np.zeros_like(z)
    for center, length, radius, sweep in [
        (-4.3, .32, .12, -.09), (-3.68, .4, .16, -.13), (-3.05, .47, .20, -.18),
        (-2.31, .54, .19, -.21), (-1.58, .65, .23, -.3), (-.85, .75, .24, -.32),
        (-.16, 1.34, .33, .16), (.58, 1.05, .24, .23), (1.23, .84, .26, .32),
        (1.88, .57, .17, .22),
    ]:
        t = depth / length
        axis = center + sweep * t - .14 * np.sin(3.8 * t) * length
        d = abs(z - axis) / radius + .86 * t ** 2
        bars = np.maximum(bars, rise(1 - d, -.3, .39))
        cores = np.maximum(cores, rise(.48 - d, -.18, .22))
    return bars[:, None] * [-62, -58, -41] + cores[:, None] * [29, 11, 3]


def brachiosaurus(z, y):
    # Stagger broad umber islands across the haunch, ribs and shoulder.
    # Shorter strokes pick up the rhythm up the neck and down the tail.
    u = z + .044 * np.sin(9 * y + z) + .026 * np.sin(14 * z - 7 * y)
    v = y + .042 * np.sin(7 * z - y) + .018 * np.sin(18 * y + 11 * z)
    patches = np.zeros_like(z)
    for center, height, radius, half_height, lean in [
        (-3.8, 2.3, .29, .24, .25), (-2.82, 2.6, .47, .41, .2),
        (-1.5, 3.14, .61, .47, .35), (-.78, 3.56, .24, .23, .15),
        (-.15, 3.3, .59, .69, .3), (-.56, 2.35, .39, .46, -.36),
        (.67, 2.76, .46, .36, .44), (1.15, 4.07, .64, .75, .42),
        (1.99, 3.34, .56, .56, -.21), (1.55, 2.58, .28, .21, .2),
        (2.57, 4.77, .57, .83, .42), (3.32, 3.78, .56, .71, -.22),
        (3.86, 5.33, .59, .76, .48), (4.29, 4.54, .25, .27, .3),
        (4.97, 6.12, .53, .74, .36), (5.98, 7.22, .45, .65, .38),
        (6.86, 8.24, .35, .52, .34), (7.58, 9.17, .26, .38, .22),
    ]:
        dy = v - height
        d = ((u - center - lean * dy) / radius) ** 2 + (dy / half_height) ** 2
        patches = np.maximum(patches, rise(1 - d, -.22, .31))
    return patches[:, None] * [-57, -72, -83]


PAINT = {"hadrosaur": edmontosaurus, "theropod": allosaurus, "sauropod": brachiosaurus}


def bake(key, source, output):
    _, vertices, _, uv, indices, _ = rig.read_mesh(source / f"{key}.glb")
    filename = f"{key}_albedo.png"
    image = Image.open(source / filename)
    assert image.mode == "RGB" and image.size == (1536, 1536)
    owner, weights = rig.raster(uv, indices, image.width)
    covered = owner >= 0
    corners = indices.reshape(-1, 3)[owner[covered]]
    # Evaluate in rest-space meters on both flanks, continuous across UV cuts.
    zy = np.zeros((len(corners), 2), np.float32)
    for i in range(3):
        zy += vertices[corners[:, i], 2:0:-1] * weights[covered][:, i, None]
    delta = np.zeros((*owner.shape, 3), np.float32)
    delta[covered] = PAINT[key](*zy.T)
    # Extend just the pigment into the gutters for bilinear and mip filtering.
    nearest = distance_transform_edt(~covered, return_distances=False, return_indices=True)
    # Leave the deepest creases alone. Keep the original scale relief in
    # the pigment and limit new saturation to the hide palette.
    original = np.asarray(image)
    pigment = delta[tuple(nearest)]
    strength = rise(original.max(axis=2).astype(np.float32), 31, 78)
    painted = original + pigment * strength[..., None]
    floor = np.minimum(original, np.ceil(.4 * painted.max(axis=2, keepdims=True)))
    pixels = np.maximum(painted, floor)
    Image.fromarray(np.uint8(np.clip(pixels + .5, 0, 255))).save(output / filename)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    if args.source.resolve() == args.output.resolve():
        parser.error("Keep the unpainted source separate from the output.")
    args.output.mkdir(parents=True, exist_ok=True)
    for model in PAINT:
        bake(model, args.source, args.output)
