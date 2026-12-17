#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow==13.0.0"]
# ///
"""Build the standalone HUD and computer artwork with Pillow and rsvg-convert.

    uv run --script tools/standalone/art/hud.py [--check] [--output DIR]

The two fonts and their OFL licenses are in assets/fonts. The viewer filters
these PNGs with premultiplied alpha over both dark and light backgrounds.
"""

import argparse
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

try:
    import PIL
    from PIL import Image, ImageFont, features
except ModuleNotFoundError as exc:
    raise SystemExit("Install Pillow 13.0.0 or run uv run --script tools/standalone/art/hud.py") from exc


ROOT = Path(__file__).resolve().parents[3]
VIEWER = ROOT / "src/viewer"
ASSETS = ROOT / "assets"
BUTTONS = ASSETS / "standalone/icons"
FONTS = (
    ("sourcesans3/SourceSans3.ttf", [600]),
    ("fraunces/Fraunces-Italic.ttf", [20, 600, 0, 1]),
    # Hud.make_theme. Retain the first two faces for the office desktop.
    ("sourcesans3/SourceSans3.ttf", [500]),
    ("fraunces/Fraunces-Italic.ttf", [22, 600, 0, 1]),
)
EXTRA = "‘’“”–—…•−€"
ASCII = "".join(chr(i) for i in range(32, 127))
CHARS = ASCII + "".join(chr(i) for i in range(160, 256)) + EXTRA
WIDTH, GAP, SIDE = 2048, 6, 128


def svg(path, size):
    # Supply just this SVG on stdin. Its paths and gradients are self-contained.
    cmd = ["rsvg-convert", "-w", str(size[0]), "-h", str(size[1])]
    try:
        raw = subprocess.check_output(cmd, input=path.read_bytes())
    except subprocess.CalledProcessError as exc:
        raise ValueError(f"Could not render {path}") from exc
    with Image.open(BytesIO(raw)) as image:
        if image.size != size:
            raise ValueError(f"Unexpected SVG size for {path}")
        return image.convert("RGBA")


def premultiplied(source, size):
    # Resize in premultiplied space so hidden colors never bleed into an edge.
    image = source.convert("RGBa").resize(size, Image.Resampling.LANCZOS)
    return Image.frombytes("RGBA", image.size, image.tobytes())


def png(image):
    data = BytesIO()
    image.save(data, format="PNG")
    return data.getvalue()


def office():
    canvas = Image.new("RGBA", (1024, 1008))
    for name, top, height in (("icons", 0, 64), ("cards", 72, 128), ("ranks", 208, 64)):
        size = (1024, height)
        layer = svg(VIEWER / f"office_{name}.svg", size)
        canvas.paste(premultiplied(layer, size), (0, top))
    # Use the remaining space beside the live map. Keep the earlier
    # shortcuts, court cards and ranks at their original pixel addresses.
    board = svg(VIEWER / "pinball.svg", (2048, 1456))
    canvas.paste(premultiplied(board, (1024, 728)), (0, 280))
    return png(canvas)


def icons():
    order = json.loads((BUTTONS / "atlas.json").read_bytes())
    groups = (("build", ASSETS / "icons/build", ".png"), ("portraits", ASSETS / "portraits", ".png"),
              ("buttons", BUTTONS, ".svg"))
    seen = set()
    for group, directory, suffix in groups:
        roster = order[group]
        found = {path.stem for path in directory.glob("*" + suffix)}
        if not roster or set(roster) != found:
            raise ValueError(f"Check atlas.json against {directory}, differences {sorted(found ^ set(roster))}")
        for stem in roster:
            key = "ui_" + stem if group == "buttons" else stem
            if key in seen or not re.fullmatch("[a-z0-9_]+", key):
                raise ValueError(f"Duplicate or invalid icon {key}")
            seen.add(key)
            path = directory / (stem + suffix)
            size = (SIDE, SIDE)
            if group == "buttons":
                yield key, premultiplied(svg(path, size), size)
            else:
                with Image.open(path) as image:
                    yield key, premultiplied(image, size)


def glyphs(canvas):
    metrics, kern, caps = [], bytearray(), []
    x = y = GAP
    bottom = 0
    for file, axes in FONTS:
        font = ImageFont.truetype(ASSETS / "fonts" / file, 48, layout_engine=ImageFont.Layout.RAQM)
        font.set_variation_by_axes(axes)
        caps.append(-font.getbbox("H", anchor="ls")[1])
        advances = {char: font.getlength(char) for char in CHARS}
        for char in CHARS:
            mask, (left, top) = font.getmask2(char, mode="L", anchor="ls")
            w, h = mask.size
            if x + w + GAP > WIDTH:
                x, y = GAP, bottom + GAP
            if w and h:
                alpha = Image.frombytes("L", (w, h), bytes(mask))
                canvas.paste(Image.merge("RGBA", (alpha,) * 4), (x, y))
            metrics.append((x, y, w, h, left, top, int(advances[char] * 64)))
            bottom = max(bottom, y + h)
            x += w + GAP * 2
        # Sixteenths of a source pixel, without ligatures. The Zig renderer
        # advances one character at a time.
        for a in ASCII:
            for b in ASCII:
                delta = font.getlength(a + b, features=["-liga"]) - advances[a] - advances[b]
                kern.append(max(-128, min(127, round(delta * 16))) & 255)
    return bottom + 2 * GAP, caps, metrics, bytes(kern)


def title_letters(canvas, x, y):
    # The lobby enlarges capitals to twice the regular HUD's source size.
    # Use the spare strip at the end of the last icon row for crisp lettering.
    file, axes = FONTS[2]
    font = ImageFont.truetype(ASSETS / "fonts" / file, 144, layout_engine=ImageFont.Layout.RAQM)
    font.set_variation_by_axes(axes)
    letters = "DINOSAURPK"
    result = [
        f'pub const title_letters = "{letters}";',
        f'pub const title_cap = {-font.getbbox("H", anchor="ls")[1]};',
        "pub const title_glyphs = [_][7]f32{",
    ]
    for letter in letters:
        mask, (left, top) = font.getmask2(letter, mode="L", anchor="ls")
        w, h = mask.size
        if x + w + GAP > WIDTH or h > SIDE:
            raise ValueError("Title letters no longer fit the HUD texture")
        alpha = Image.frombytes("L", (w, h), bytes(mask))
        canvas.paste(Image.merge("RGBA", (alpha,) * 4), (x, y))
        metrics = (x, y, w, h, left, top, int(font.getlength(letter) * 64))
        result.append("    .{ " + ", ".join(map(str, metrics)) + " },")
        x += w + GAP * 2
    return result + ["};"]


def atlas():
    if not features.check("raqm"):
        raise ValueError("The font atlas needs Pillow with libraqm. Use the pinned Linux wheel.")
    canvas = Image.new("RGBA", (WIDTH, 2048))
    row, caps, metrics, kern = glyphs(canvas)
    pitch = SIDE + 2 * GAP
    columns = WIDTH // pitch
    names = []
    for i, (name, image) in enumerate(icons()):
        names.append(name)
        canvas.paste(image, (GAP + i % columns * pitch, row + i // columns * pitch))
    last, column = divmod(len(names) - 1, columns)
    letters = title_letters(canvas, GAP + (column + 1) * pitch, row + last * pitch)
    height = (row + last * pitch + SIDE + GAP + 3) & ~3
    if height > canvas.height:
        raise ValueError("Icons no longer fit the HUD texture")
    # Keep the original title illustration at its native aspect ratio
    # and reserve 1032 rows for the live map and office below the atlas.
    boot_y = height + 8
    with Image.open(ASSETS / "boot.png") as source:
        boot = source.convert("RGBA").resize((1536, 1056), Image.Resampling.LANCZOS)
    height = boot_y + boot.height
    if height + 1032 > 4096:
        raise ValueError("HUD exceeds the browser texture budget")
    canvas = canvas.crop((0, 0, WIDTH, height))
    canvas.paste(boot, (0, boot_y))
    lines = [
        "// Generated by tools/standalone/art/hud.py",
        f"pub const boot = [_]f32{{ 0, {boot_y}, {boot.width}, {boot.height} }};",
        f"pub const width = {WIDTH};",
        f"pub const height = {height};",
        f"pub const side = {SIDE};",
        f"pub const gap = {GAP};",
        f"pub const row = {row};",
        "pub const caps = [_]f32{ " + ", ".join(map(str, caps)) + " };",
        "pub const extra = [_]u21{ " + ", ".join(repr(c) for c in EXTRA) + " };",
        *letters,
        "pub const icons = [_][]const u8{",
    ]
    lines.extend(f'    "{name}",' for name in names)
    lines.extend(("};", "// x, y, width, height, left, top, advance in 1/64 px",
                  "pub const glyphs = [_][7]f32{"))
    lines.extend("    .{ " + ", ".join(map(str, metric)) + " }," for metric in metrics)
    lines.append("};")
    return {
        "atlas.rgba": png(canvas.crop((0, 0, WIDTH, height))),
        "atlas.kern": kern,
        "atlas.zig": ("\n".join(lines) + "\n").encode(),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=VIEWER, help="destination or comparison directory")
    parser.add_argument("--check", action="store_true", help="compare without writing any outputs")
    parser.add_argument("--only", choices=("atlas", "office"), help="build or check one texture group")
    args = parser.parse_args()
    if PIL.__version__ != "13.0.0":
        raise ValueError(f"Use Pillow 13.0.0 for matching font and image data. Found {PIL.__version__}.")
    if not shutil.which("rsvg-convert"):
        raise ValueError("Install rsvg-convert from librsvg and make it available on PATH.")
    products = {} if args.only == "office" else atlas()
    if args.only != "atlas":
        products["office.rgba"] = office()
    if not args.check:
        args.output.mkdir(parents=True, exist_ok=True)
    stale = []
    for name, data in products.items():
        path = args.output / name
        if not path.is_file() or path.read_bytes() != data:
            if args.check:
                stale.append(str(path))
            else:
                with tempfile.TemporaryDirectory(dir=args.output) as tmp:
                    new = Path(tmp, name)
                    new.write_bytes(data)
                    os.replace(new, path)
        print(f"{name} {len(data):,} bytes {sha256(data).hexdigest()}")
    if stale:
        raise ValueError("Rebuild " + ", ".join(stale) + " or check the font and SVG renderer versions.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError) as exc:
        raise SystemExit(f"HUD build failed: {exc}") from exc
