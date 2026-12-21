"""Bake markings from the original installed albedos. See docs/models.md."""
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


def patches(u, v, marks):
    pigment = np.zeros_like(u)
    for center, height, radius, half_height, lean in marks:
        dy = v - height
        d = ((u - center - lean * dy) / radius) ** 2 + (dy / half_height) ** 2
        pigment = np.maximum(pigment, rise(1 - d, -.22, .31))
    return pigment


def brachiosaurus(z, y):
    # Stagger broad umber islands across the haunch, ribs and shoulder.
    # Shorter strokes pick up the rhythm up the neck and down the tail.
    u = z + .044 * np.sin(9 * y + z) + .026 * np.sin(14 * z - 7 * y)
    v = y + .042 * np.sin(7 * z - y) + .018 * np.sin(18 * y + 11 * z)
    islands = patches(u, v, [
        (-3.8, 2.3, .29, .24, .25), (-2.82, 2.6, .47, .41, .2),
        (-1.5, 3.14, .61, .47, .35), (-.78, 3.56, .24, .23, .15),
        (-.15, 3.3, .59, .69, .3), (-.56, 2.35, .39, .46, -.36),
        (.67, 2.76, .46, .36, .44), (1.15, 4.07, .64, .75, .42),
        (1.99, 3.34, .56, .56, -.21), (1.55, 2.58, .28, .21, .2),
        (2.57, 4.77, .57, .83, .42), (3.32, 3.78, .56, .71, -.22),
        (3.86, 5.33, .59, .76, .48), (4.29, 4.54, .25, .27, .3),
        (4.97, 6.12, .53, .74, .36), (5.98, 7.22, .45, .65, .38),
        (6.86, 8.24, .35, .52, .34), (7.58, 9.17, .26, .38, .22),
    ])
    return islands[:, None] * [-57, -72, -83]


def deinonychus(z, y):
    # Swept groups of coverts above the banded forearms, in pre-scale meters.
    back = np.interp(z, [-2.7, -1, .5, 1.7], [2.76, 2.64, 2.76, 2.81])
    depth = back - y
    u = z + .78 * depth + .025 * np.sin(23 * z + 15 * depth)
    fans = patches(u, depth, [
        (-1.76, .04, .19, .28, 0), (-1.09, .07, .23, .32, 0),
        (-.35, .12, .31, .48, 0), (.52, .25, .37, .67, 0),
        (1.4, .21, .32, .58, 0), (2.02, .11, .19, .38, 0),
    ])
    tips = rise(depth, .09, .37)
    return fans[:, None] * ([-72, -66, -49] + tips[:, None] * [56, 24, 8])


def thescelosaurus(z, y):
    # Olive scallops with pale seeds along the crown of the striped hip.
    ridge = np.interp(z, [-1.4, -.7, .2, .7, 1.1], [1.42, 1.6, 1.78, 1.74, 1.66])
    depth = ridge - y
    wave = np.cos(16 * z + 3 * depth + .45 * np.sin(6 * z))
    fade = rise(z, -1.36, -.7) * rise(-z, -1.1, -.76)
    edge = .24 + .07 * wave + .06 * np.cos(4 * z)
    cape = rise(edge - depth, -.055, .065)
    seeds = patches(z, depth, [
        (-.85, .13, .06, .035, .7), (-.44, .17, .09, .054, -.55),
        (-.05, .21, .085, .068, -.45), (.33, .15, .12, .056, .5),
        (.75, .11, .08, .045, .55),
    ])
    return fade[:, None] * (cape[:, None] * [-74, -57, -34]
                            + seeds[:, None] * [101, 77, 44])


def spinosaurus(z, y):
    # Carry the tail's lateral line below the sail, widening over the hip.
    knots = [-6.8, -5, -3, -1.5, -.3, .9, 2.6, 3.7]
    path = np.interp(z, knots, [1.04, 1.61, 1.87, 2.18, 2.47, 2.26, 2.39, 2.85])
    width = np.interp(z, knots, [.12, .24, .29, .36, .57, .45, .31, .19])
    h = (y - path) / width + .045 * np.sin(8 * z)
    fade = rise(z, -6.8, -5.1) * rise(-z, -3.7, -2.8)
    band = rise(1 - abs(h), -.14, .36)
    # Let the pale belly cut into the band in long, irregular channels.
    breaks = patches(z, h + .08 * np.sin(6 * z), [
        (-5.4, -.68, .4, .56, .19), (-4.46, -.46, .31, .32, .22),
        (-3.4, -.67, .57, .57, .47), (-2.04, -.56, .44, .44, .42),
        (-1.44, -.72, .16, .26, .21), (-.46, -.6, .52, .73, .29),
        (.81, -.76, .32, .44, -.26), (1.81, -.5, .56, .48, -.42),
        (2.8, -.65, .29, .37, -.28),
    ])
    return fade[:, None] * (band[:, None] * [-74, -63, -46]
                            + (band * breaks)[:, None] * [86, 65, 41])


def tyrannosaurus(z, y):
    # Merge the blue-gray mottles into broken saddles short of the shoulder.
    u = z + .065 * np.sin(7 * y - z) + .038 * np.sin(11 * z + 8 * y)
    v = y + .08 * np.sin(6 * z + y) + .035 * np.cos(12 * y - 7 * z)
    saddles = patches(u, v, [
        (-4, 3.31, .22, .36, .21), (-3.19, 3.62, .36, .56, .43),
        (-2.14, 3.93, .47, .75, .34), (-1.6, 3.3, .19, .23, .3),
        (-.85, 4.42, .72, .82, .16), (-.65, 3.7, .4, .66, -.35),
        (-.04, 3.31, .22, .32, -.32), (.69, 4.49, .58, .92, -.37),
        (1.38, 3.68, .28, .39, -.45), (1.98, 4.57, .42, .55, -.44),
    ])
    return saddles[:, None] * [-57, -49, -30]


def quetzalcoatlus(z, y):
    # Only for the item-16 sources (96e0d7a). The one walking and flying
    # model of 2026-12-20 paints its crest in its own texture.
    # Match the flight mesh's madder crown. Follow the brow down toward the
    # bill, fading before the eye and the pale stripe above it.
    brow = np.interp(z, [2.03, 2.27, 2.52, 2.73, 2.94, 3.04],
                        [4.49, 4.48, 4.43, 4.36, 4.23, 4.2])
    crest = rise(z, 2.04, 2.13) * rise(-z, -3.04, -2.91) * rise(y - brow, 0, .055)
    return crest[:, None]


PAINT = {
    "pterosaur": quetzalcoatlus,
    "hadrosaur": edmontosaurus, "theropod": allosaurus, "sauropod": brachiosaurus,
    "raptor": deinonychus, "thescelosaur": thescelosaurus,
    "spinosaur": spinosaurus, "tyrannosaur": tyrannosaurus,
}


def bake(key, source, output):
    _, vertices, _, uv, indices, _ = rig.read_mesh(source / f"{key}.glb")
    filename = f"{key}_albedo.png"
    image = Image.open(source / filename)
    assert image.mode == "RGB" and image.size == (1536, 1536)
    if key == "pterosaur":
        # A tiny cheek triangle (24551) spans most of the crest in UV space.
        # Rasterize the crown last so the ridge owns those overlapping texels.
        faces = indices.reshape(-1, 3)
        indices = faces[np.argsort(vertices[faces, 1].mean(axis=1), kind="stable")]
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
    original = np.asarray(image)
    pigment = delta[tuple(nearest)]
    if key == "pterosaur":
        # Glaze the dark sides and the pale base with the same madder.
        # Adding red to both leaves a bright line above the eye.
        pixels = original + .82 * pigment * (np.array([130, 38, 48]) - original)
    else:
        # Keep the original scale relief and limit saturation to the hide palette.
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
