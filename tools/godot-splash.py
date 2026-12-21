"""Stamp the version on the boot plate Godot shows at startup.

Reads assets/boot.png, writes godot/boot.png with the version label centered
in the dark band under the title, where Godot's own logo sat before the
0.5.0 frontend had a splash of its own (Matt, 2026-12-20).

    python3 tools/godot-splash.py            # v0.5.0-dev from build.zig.zon (the committed file)
    python3 tools/godot-splash.py --commit   # adds +g<commit> to a -dev or -beta version, as the export scripts do
    python3 tools/godot-splash.py --check    # exit 1 if godot/boot.png names another version

Needs Pillow (uv run --with pillow python3 tools/godot-splash.py ... where it is missing).
"""
import argparse
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "standalone"))
from build_version import package_version  # noqa: E402

SRC = ROOT / "assets" / "boot.png"
OUT = ROOT / "godot" / "boot.png"
FONT = ROOT / "assets" / "fonts" / "sourcesans3" / "SourceSans3.ttf"
GOLD = (250, 199, 92)  # the title's gold
KEY = "Version"  # PNG text chunk that records what was stamped


def version_label(with_commit):
    version = package_version((ROOT / "build.zig.zon").read_text())
    text = f"v{version}"
    # A release (no -dev or -beta suffix) shows only its number (Matt, 2026-12-21).
    if with_commit and "-" in version:
        commit = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"],
                                capture_output=True, text=True, check=True).stdout.strip()
        text += f"+g{commit[:8]}"
    return text


def stamp(text, out):
    from PIL import Image, ImageDraw, ImageFont, PngImagePlugin
    im = Image.open(SRC).convert("RGB")
    draw = ImageDraw.Draw(im)
    font = ImageFont.truetype(str(FONT), 30)
    font.set_variation_by_name("Medium")
    # Centered in the empty band below the title (rows ~900-1100 of 1100),
    # high enough to stay clear of the browser's progress bar in the bottom fifth.
    w = draw.textlength(text, font=font)
    x = (im.width - w) / 2
    y = 948
    # Dimmer than the title so it reads as a tag, not a heading.
    color = tuple(int(c * 0.62 + 9 * 0.38) for c in GOLD)
    draw.text((x, y), text, font=font, fill=color)
    info = PngImagePlugin.PngInfo()
    info.add_text(KEY, text)
    im.save(out, pnginfo=info, optimize=True)


def stamped(path):
    from PIL import Image
    try:
        return Image.open(path).text.get(KEY)
    except FileNotFoundError:
        return None


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--commit", action="store_true", help="add +g<commit> to the label")
    parser.add_argument("--check", action="store_true", help="check godot/boot.png against build.zig.zon")
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args()
    want = version_label(args.commit)
    if args.check:
        have = stamped(args.out)
        if have != want:
            print(f"godot-splash: {args.out} says {have!r}, build.zig.zon wants {want!r}. "
                  "Run python3 tools/godot-splash.py", file=sys.stderr)
            return 1
        print(f"godot-splash: {want}")
        return 0
    stamp(want, args.out)
    print(f"godot-splash: {args.out} stamped {want}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
