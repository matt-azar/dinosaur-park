"""Clean the generated buildings' color textures: take out rust streaks, moss,
soot and blotchy stains so the buildings look kept rather than derelict
(Matt, 2026-12-09). Only the pictures change; anything modeled into the mesh
(a vine, a broken edge) stays.

    uv run --with numpy --with scipy --with pillow python tools/environment/clean.py [names...] [--force] [--out=DIR]

Works on `assets/environment/<name>.jpg` in place and notes what it has done
in `assets/environment/cleaned.json`, so a second run changes nothing (the
steps are not idempotent: `--force` only on a restored original). A new
building from `prepare.py` should be run through it once, then imported.

How: a texture is an atlas of small islands, so everything is judged per
pixel against the *clean* pixels round it (masked blurs), never by blurring
the picture itself:
- dirt = rust (orange), growth (saturated green) or soot (much darker than
  the surface round it); a dirt pixel mostly surrounded by one clean surface
  takes that surface's color, with its own fine light and dark kept;
- on what is left, blotches a few centimeters across are evened out (the
  light and dark of a patch is pulled toward the average round it) while
  texture finer than that (corrugation, boards, tiles) is untouched.
"""
import json
import pathlib
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

ROOT = pathlib.Path(__file__).resolve().parents[2] / "assets" / "environment"
DONE = ROOT / "cleaned.json"

# The outpost-style models (sage sheet roofs): rust streaks are taken off
# their roofs. The earlier models have warm painted trim beside cool roofs,
# which that step cannot tell from rust, so they get the other steps only.
OUTPOST = [
    "welcome_center", "first_aid", "fossil_museum", "restaurant_tidewater",
    "restaurant_orchard", "food_stand_tidewater", "food_stand_orchard",
    "rd_workshop", "cleaning_hut", "bus_depot", "bus_stop", "maintenance_shop",
    "landscaping_shed", "guest_office", "dome_entrance", "balloon_kiosk",
    "security_post", "staff_lodge", "camp_cabin",
]

# (The resort made again on 2026-12-09 is listed in cleaned.json and must stay
# as it is: it came out clean, and its plants would be taken for growth.)
# Every building model. Vehicles, the balloon, feeders, furniture and foliage
# are left as they are.
BUILDINGS = [
    "welcome_center", "entrance", "first_aid", "fossil_museum", "restaurant",
    "restaurant_tidewater", "restaurant_orchard", "food_stand",
    "food_stand_tidewater", "food_stand_orchard", "drinks_stand",
    "souvenir_shop", "restroom", "shelter", "tour_station", "fossil_lab",
    "hatchery", "ranger_station", "park_hq", "resort", "rd_workshop",
    "cleaning_hut", "bus_depot", "bus_stop", "maintenance_shop",
    "landscaping_shed", "guest_office", "dome_entrance", "balloon_kiosk",
    "viewing_dome", "viewing_platform", "viewing_tower", "security_post", "staff_lodge", "camp_cabin",
]


def hsv(rgb):
    mx = rgb.max(-1)
    mn = rgb.min(-1)
    d = mx - mn
    s = np.where(mx > 1e-4, d / np.maximum(mx, 1e-4), 0)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    dd = np.maximum(d, 1e-5)
    h = np.where(mx == r, ((g - b) / dd) % 6, np.where(mx == g, (b - r) / dd + 2, (r - g) / dd + 4)) * 60
    return h, s, mx


def blur(a, sigma):
    return ndi.gaussian_filter(a, sigma, mode="nearest")


def masked(a, w, sigma):
    """Average of `a` over the pixels weighted by `w`, and how much weight there was."""
    den = blur(w, sigma)
    if a.ndim == 3:
        num = np.stack([blur(a[..., i] * w, sigma) for i in range(a.shape[-1])], -1)
        return num / np.maximum(den, 1e-4)[..., None], den
    return blur(a * w, sigma) / np.maximum(den, 1e-4), den


def clean(rgb, strength=1.0, rust=True):
    n = rgb.shape[0] / 1024.0
    h, s, v = hsv(rgb)
    lum = rgb @ np.array([0.299, 0.587, 0.114], np.float32)

    growth = (h > 62) & (h < 150) & (s > 0.36) & (v > 0.12)
    dark = lum < 0.13
    host = (~growth & ~dark).astype(np.float32)

    # What the clean surface round each pixel looks like.
    near, wn = masked(rgb, host, 5.0 * n)
    near_l = near @ np.array([0.299, 0.587, 0.114], np.float32)
    soot = (lum < near_l * 0.5) & (near_l > 0.3) & ~dark
    host2 = host * (~soot)
    near, wn = masked(rgb, host2, 5.0 * n)
    near_l = near @ np.array([0.299, 0.587, 0.114], np.float32)
    # A surface, not a jumble of small parts: the clean pixels round it agree.
    var, _ = masked((rgb - near) ** 2, host2, 5.0 * n)
    even = np.clip(1.0 - np.sqrt(var.sum(-1)) / 0.22, 0, 1)

    # Growth and soot: a dirt pixel mostly surrounded by one even surface.
    dirt = (growth | soot).astype(np.float32)
    frac = wn / np.maximum(wn + blur(dirt, 5.0 * n), 1e-4)
    amount = dirt * np.clip((frac - 0.4) / 0.2, 0, 1) * np.clip(wn / 0.2, 0, 1) * even

    # Rust and timber share a hue, so rust counts only where the surface round
    # it is cool-colored sheet (sage, blue, gray-green roofing): timber trim
    # on a wall and timber next to a roof in the atlas are left alone.
    hh, hs, hv = h, s, v
    cool = ((hh > 75) & (hh < 250) & (hs > 0.07) & (hv > 0.3) & ~growth & ~soot).astype(np.float32)
    sheet, wc = masked(rgb, cool, 7.0 * n)
    sheet_l = sheet @ np.array([0.299, 0.587, 0.114], np.float32)
    warm = (rgb[..., 0] - rgb[..., 2]) - (sheet[..., 0] - sheet[..., 2])
    litm = lum > 0.13
    warmish = litm & (cool < 0.5) & (warm > 0.05)
    # Broad warm areas are timber or tiles, not streaks: they count against.
    r = int(round(10 * n))
    yy, xx = np.ogrid[-r:r + 1, -r:r + 1]
    big = ndi.binary_opening(warmish, structure=(xx * xx + yy * yy <= r * r))
    other = (litm & (cool < 0.5) & (~warmish | big)).astype(np.float32)
    share = wc / np.maximum(wc + blur(other, 7.0 * n), 1e-4)
    rusty = np.clip((warm - 0.05) / 0.07, 0, 1) * (lum > 0.4 * sheet_l) * (1 - cool) * (~big)
    amount_r = rusty * np.clip((share - 0.5) / 0.15, 0, 1) * np.clip(wc / 0.12, 0, 1)
    amount = np.clip(blur(amount, 0.8 * n) * 1.4, 0, 1) * strength
    paint = (s > 0.55) & (v > 0.7)
    amount_r = amount_r * (~paint)
    amount_r = np.clip(blur(amount_r, 0.8 * n) * 1.4, 0, 1) * strength * (1.0 if rust else 0.0)

    # Replacement: the surface's color with the pixel's own fine detail.
    fine = lum - blur(lum, 1.2 * n)
    fill = np.clip(near + fine[..., None] * 0.5, 0, 1)
    out = rgb + (fill - rgb) * amount[..., None]
    fill = np.clip(sheet + fine[..., None] * 0.5, 0, 1)
    out = out + (fill - out) * amount_r[..., None]
    if rust:
        # Holes, tears and patches painted well inside a sheet roof.
        sheet2, wc2 = masked(rgb, cool, 12.0 * n)
        hole = (1 - cool) * np.clip((wc2 - 0.6) / 0.12, 0, 1)
        hole = np.clip(blur(hole, 0.8 * n) * 1.4, 0, 1) * strength
        fill = np.clip(sheet2 + fine[..., None] * 0.3, 0, 1)
        out = out + (fill - out) * hole[..., None]

    # Even out blotches on what is clean: mid-scale light and dark toward the
    # wider average, per surface.
    lum2 = out @ np.array([0.299, 0.587, 0.114], np.float32)
    ok = (lum2 > 0.2).astype(np.float32)
    small, ws = masked(lum2, ok, 3.0 * n)
    wide, ww = masked(lum2, ok, 22.0 * n)
    gain = np.where((ws > 0.3) & (ww > 0.3), wide / np.maximum(small, 0.05), 1.0)
    gain = np.clip(gain, 0.8, 1.6) ** (0.55 * strength)
    gain = 1.0 + (gain - 1.0) * ok * even
    out = np.clip(out * gain[..., None], 0, 1)

    # Gray-green and brown tinges on pale walls: pull pale, weakly colored
    # pixels toward the wider color of the wall.
    h3, s3, v3 = hsv(out)
    pale = ((v3 > 0.55) & (s3 < 0.3)).astype(np.float32)
    wall, wp = masked(out, pale, 14.0 * n)
    wl = wall @ np.array([0.299, 0.587, 0.114], np.float32)
    ol = out @ np.array([0.299, 0.587, 0.114], np.float32)
    tint = wall * (ol / np.maximum(wl, 0.05))[..., None]
    k = pale * np.clip((wp - 0.4) / 0.3, 0, 1) * 0.6 * strength
    out = out + (np.clip(tint, 0, 1) - out) * k[..., None]
    return np.clip(out, 0, 1)


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    force = "--force" in sys.argv
    out_dir = None
    for a in sys.argv[1:]:
        if a.startswith("--out="):
            out_dir = pathlib.Path(a[6:])
    done = json.loads(DONE.read_text()) if DONE.exists() else []
    for name in args or BUILDINGS:
        path = ROOT / (name + ".jpg")
        if not path.exists():
            print("missing", name)
            continue
        if name in done and not force and out_dir is None:
            print("already clean", name)
            continue
        rgb = np.asarray(Image.open(path).convert("RGB"), np.float32) / 255
        res = clean(rgb, 1.0, name in OUTPOST)
        changed = float(np.abs(res - rgb).mean()) * 255
        image = Image.fromarray((res * 255 + 0.5).astype(np.uint8))
        if out_dir is not None:
            out_dir.mkdir(parents=True, exist_ok=True)
            image.save(out_dir / (name + ".jpg"), quality=92)
        else:
            image.save(path, quality=92, subsampling=0)
            if name not in done:
                done.append(name)
        print("%-22s mean change %.1f / 255" % (name, changed))
    if out_dir is None:
        DONE.write_text(json.dumps(sorted(done), indent=1) + "\n")


if __name__ == "__main__":
    main()
