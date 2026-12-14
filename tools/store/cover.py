"""Letters the itch.io cover (2026-12-14): the game's title over a picture from
`--shots` (scripts/store_shots.gd), saved at itch.io's 630 x 500 and at twice
that for sharp screens.

    python3 tools/store/cover.py SHOT.png OUT_STEM [top|bottom]

SHOT.png is best rendered at four times the cover (2520 x 2000): the letters are
drawn at that size and everything is scaled down together, which smooths the
fences' and leaves' edges. Writes OUT_STEM.png (630 x 500) and
OUT_STEM@2x.png (1260 x 1000). The title is the title screen's own (Open Sans,
the engine's default face, in Hud.ACCENT gold, letter-spaced), heavier for a
small picture. The font is fetched once into the tool cache.
"""
import os
import sys
import urllib.request

from PIL import Image, ImageDraw, ImageFilter, ImageFont

COVER = (630, 500)
ACCENT = (250, 199, 92)          # Hud.ACCENT, Color(0.98, 0.78, 0.36)
FONT_URL = "https://raw.githubusercontent.com/google/fonts/main/ofl/opensans/OpenSans%5Bwdth%2Cwght%5D.ttf"


def font_path() -> str:
    cache = os.environ.get("DINOPARK_CACHE") or (
        "/mnt/project-files/tool-cache" if os.path.isdir("/mnt/project-files/tool-cache") else os.path.expanduser("~/.cache/dinopark"))
    path = os.path.join(cache, "OpenSans-variable.ttf")
    if not os.path.exists(path):
        os.makedirs(cache, exist_ok=True)
        urllib.request.urlretrieve(FONT_URL, path)
    return path


def spaced_width(font, text, tracking):
    return sum(font.getlength(ch) for ch in text) + tracking * (len(text) - 1)


def draw_spaced(draw, xy, text, font, tracking, **kw):
    x, y = xy
    for ch in text:
        draw.text((x, y), ch, font=font, **kw)
        x += font.getlength(ch) + tracking


def main():
    src, stem = sys.argv[1], sys.argv[2]
    place = sys.argv[3] if len(sys.argv) > 3 else "bottom"
    shot = Image.open(src).convert("RGB")
    k = shot.width / COVER[0]          # drawing scale: 4 for a 2520-wide shot
    W, H = shot.size
    text = "DINOSAUR PARK"

    font = ImageFont.truetype(font_path(), 100)
    font.set_variation_by_name("ExtraBold")
    tracking_em = 0.10
    # Size the title to span most of the width.
    want_w = W * 0.86
    size = 100 * want_w / spaced_width(font, text, 100 * tracking_em)
    font = ImageFont.truetype(font_path(), int(size))
    font.set_variation_by_name("ExtraBold")
    tracking = size * tracking_em
    tw = spaced_width(font, text, tracking)
    asc, desc = font.getmetrics()
    cap = font.getbbox("D")[3] - font.getbbox("D")[1]
    cap_top = font.getbbox("D")[1]
    x = (W - tw) / 2
    margin = H * 0.07
    if place == "top":
        y = margin - cap_top
    else:
        y = H - margin - cap - cap_top

    # A soft dark band behind the letters so they read over any picture.
    band = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(band)
    reach = cap * 3.2
    for i in range(int(reach)):
        a = int(170 * (1 - i / reach) ** 1.6)
        row = (H - 1 - i) if place == "bottom" else i
        bd.line([(0, row), (W, row)], fill=a)
    shade = Image.new("RGB", (W, H), (12, 10, 6))
    img = Image.composite(shade, shot, band)

    # Shadow: the letters blurred and offset.
    sh = Image.new("L", (W, H), 0)
    draw_spaced(ImageDraw.Draw(sh), (x + 1.5 * k, y + 2.5 * k), text, font, tracking, fill=200,
                stroke_width=int(2.5 * k), stroke_fill=200)
    sh = sh.filter(ImageFilter.GaussianBlur(3 * k))
    img = Image.composite(Image.new("RGB", (W, H), (0, 0, 0)), img, sh)

    # Letters: a dark outline, then gold that is lighter at the top.
    mask = Image.new("L", (W, H), 0)
    draw_spaced(ImageDraw.Draw(mask), (x, y), text, font, tracking, fill=255)
    edge = Image.new("L", (W, H), 0)
    draw_spaced(ImageDraw.Draw(edge), (x, y), text, font, tracking, fill=255,
                stroke_width=int(1.6 * k), stroke_fill=255)
    img = Image.composite(Image.new("RGB", (W, H), (38, 24, 8)), img, edge)
    grad = Image.new("RGB", (W, H))
    gd = ImageDraw.Draw(grad)
    top, bottom = y + cap_top, y + cap_top + cap
    light = (255, 226, 150)
    deep = (226, 160, 58)
    for row in range(H):
        t = min(1.0, max(0.0, (row - top) / max(1.0, bottom - top)))
        col = tuple(int(light[i] + (deep[i] - light[i]) * t) for i in range(3))
        gd.line([(0, row), (W, row)], fill=col)
    img = Image.composite(grad, img, mask)

    img.resize((COVER[0] * 2, COVER[1] * 2), Image.LANCZOS).save(stem + "@2x.png", optimize=True)
    img.resize(COVER, Image.LANCZOS).save(stem + ".png", optimize=True)
    print("COVER %s.png and %s@2x.png" % (stem, stem))


if __name__ == "__main__":
    main()
