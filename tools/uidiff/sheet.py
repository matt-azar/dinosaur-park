#!/usr/bin/env python3
"""Render contact sheets for the interface comparison with Godot 0.3.1.

Reads the 0.3.1 screenshots (.zig-cache/uidiff/ref-shots/<view>.png), the
rasterized Zig HUD shots (.zig-cache/uidiff/zig-shots/<view>.rgba), the two
element JSONL logs, and the Zig test's diff report (.zig-cache/uidiff/report.jsonl).
Does NOT re-implement diffing: every caption and crop comes straight from report.jsonl.
"""
import argparse
import datetime
import html
import json
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
W, H = 1600, 900
HALF_W, HALF_H = 800, 450


def load_jsonl(path: Path) -> dict[str, list[dict]]:
    by_view: dict[str, list[dict]] = {}
    if not path.is_file():
        return by_view
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        row = json.loads(line)
        by_view.setdefault(row["view"], []).append(row)
    return by_view


def load_zig_rgba(path: Path) -> Image.Image:
    raw = path.read_bytes()
    return Image.frombytes("RGBA", (W, H), raw).convert("RGB")


def box_of(row: dict) -> tuple[float, float, float, float] | None:
    if row["kind"] == "text":
        em = float(row.get("em", 14.0))
        x = float(row["x"])
        base = float(row["base"])
        w = max(4.0, float(row.get("w", em)))
        return (x, base - em * 0.85, x + w, base + em * 0.2)
    if "x" in row and "y" in row and "w" in row and "h" in row:
        x, y, w, h = float(row["x"]), float(row["y"]), float(row["w"]), float(row["h"])
        if w > 0 and h > 0:
            return (x, y, x + w, y + h)
    return None


def make_diff_image(ref: Image.Image, zig: Image.Image) -> Image.Image:
    diff = ImageChops.difference(ref, zig)
    # Amplify subtle color/text deltas while keeping flat background dark.
    return diff.point(lambda p: min(255, p * 4))


def make_overlay_image(ref: Image.Image, zig: Image.Image, ref_rows: list[dict], zig_rows: list[dict]) -> Image.Image:
    base = Image.blend(ref, zig, 0.5)
    draw = ImageDraw.Draw(base)
    for row in ref_rows:
        if row.get("clipped") or row.get("z", 0) < 0:
            continue
        b = box_of(row)
        if b:
            draw.rectangle(b, outline=(0, 217, 102), width=1)
    for row in zig_rows:
        b = box_of(row)
        if b:
            draw.rectangle(b, outline=(255, 46, 166), width=1)
    return base


def crop_pair(ref: Image.Image, zig: Image.Image, box: list[float] | None, pad: int = 18, scale: int = 3) -> Image.Image:
    if not box or len(box) != 4:
        return Image.new("RGB", (320, 64), (240, 240, 240))
    x, y, w, h = box
    x0 = max(0, int(x - pad))
    y0 = max(0, int(y - pad))
    x1 = min(W, int(x + max(w, 8) + pad))
    y1 = min(H, int(y + max(h, 8) + pad))
    if x1 <= x0 or y1 <= y0:
        return Image.new("RGB", (320, 64), (240, 240, 240))
    cr = ref.crop((x0, y0, x1, y1))
    cz = zig.crop((x0, y0, x1, y1))
    max_cw = 340
    max_ch = 110
    s = min(scale, max_cw / max(1, cr.width), max_ch / max(1, cr.height))
    s = max(0.5, s)
    nw = max(1, int(cr.width * s))
    nh = max(1, int(cr.height * s))
    cr = cr.resize((nw, nh), Image.NEAREST)
    cz = cz.resize((nw, nh), Image.NEAREST)
    out = Image.new("RGB", (nw * 2 + 8, nh), (220, 224, 222))
    out.paste(cr, (0, 0))
    out.paste(cz, (nw + 8, 0))
    return out


def render_sheet(view: str, ref: Image.Image, zig: Image.Image, ref_rows: list[dict], zig_rows: list[dict], diffs: list[dict], out_path: Path) -> None:
    font = ImageFont.load_default()
    top = sorted(diffs, key=lambda r: float(r.get("magnitude", 0.0)), reverse=True)[:8]
    rows_h = len(top) * 140 + (24 if top else 0)
    header_h = 46
    sheet_h = header_h + HALF_H * 2 + 64 + rows_h + 16
    sheet = Image.new("RGB", (W, sheet_h), (244, 246, 244))
    draw = ImageDraw.Draw(sheet)

    counts: dict[str, int] = {}
    for d in diffs:
        st = d.get("status", "DIFF")
        counts[st] = counts.get(st, 0) + 1
    summary = ", ".join(f"{k}={v}" for k, v in sorted(counts.items())) or "0 diffs"
    draw.rectangle((0, 0, W, header_h), fill=(29, 44, 38))
    draw.text((16, 15), f"{view}  |  Godot 0.3.1 (green) vs Zig 0.5.0-dev (magenta)  |  1600x900  |  {summary}", fill=(243, 231, 203), font=font)

    y = header_h + 6
    draw.text((8, y), "Godot 0.3.1", fill=(30, 74, 72), font=font)
    draw.text((HALF_W + 8, y), "Zig 0.5.0-dev", fill=(168, 67, 47), font=font)
    y += 18
    sheet.paste(ref.resize((HALF_W, HALF_H), Image.BILINEAR), (0, y))
    sheet.paste(zig.resize((HALF_W, HALF_H), Image.BILINEAR), (HALF_W, y))
    y += HALF_H + 8

    draw.text((8, y), "Pixel difference (4x amplified)", fill=(43, 35, 29), font=font)
    draw.text((HALF_W + 8, y), "Element boxes (0.3.1 green / Zig magenta)", fill=(43, 35, 29), font=font)
    y += 18
    sheet.paste(make_diff_image(ref, zig).resize((HALF_W, HALF_H), Image.BILINEAR), (0, y))
    sheet.paste(make_overlay_image(ref, zig, ref_rows, zig_rows).resize((HALF_W, HALF_H), Image.BILINEAR), (HALF_W, y))
    y += HALF_H + 16

    if top:
        draw.text((16, y), "Top differences (3x crops: 0.3.1 left, Zig right)", fill=(29, 44, 38), font=font)
        y += 22
        for d in top:
            box = d.get("ref_box") or d.get("zig_box")
            pair = crop_pair(ref, zig, box)
            sheet.paste(pair, (16, y))
            tx = 16 + pair.width + 18
            draw.text((tx, y + 6), f"[{d.get('status','?')}] {d.get('element','')}  ·  {d.get('field','')}", fill=(29, 44, 38), font=font)
            draw.text((tx, y + 26), f"0.3.1: {str(d.get('ref',''))[:110]}", fill=(0, 120, 60), font=font)
            draw.text((tx, y + 46), f"Zig:   {str(d.get('zig',''))[:110]}", fill=(180, 20, 110), font=font)
            y += 136
    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_path)


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--ref-shots", type=Path, default=ROOT / ".zig-cache/uidiff/ref-shots")
    p.add_argument("--zig-shots", type=Path, default=ROOT / ".zig-cache/uidiff/zig-shots")
    p.add_argument("--ref-jsonl", type=Path, default=ROOT / "tests/fixtures/uidiff/godot-0.3.1.jsonl")
    p.add_argument("--zig-jsonl", type=Path, default=ROOT / ".zig-cache/uidiff/zig.jsonl")
    p.add_argument("--report", type=Path, default=ROOT / ".zig-cache/uidiff/report.jsonl")
    p.add_argument("--out", type=Path, default=ROOT / ".zig-cache/uidiff/ui-diff" / datetime.date.today().isoformat())
    p.add_argument("--view", default="", help="comma-separated view prefixes")
    args = p.parse_args()

    ref_elems = load_jsonl(args.ref_jsonl)
    zig_elems = load_jsonl(args.zig_jsonl)
    report = load_jsonl(args.report)
    prefixes = [x.strip() for x in args.view.split(",") if x.strip()]

    views = sorted(set(ref_elems) | set(zig_elems))
    if prefixes:
        views = [v for v in views if any(v.startswith(pr) for pr in prefixes)]

    args.out.mkdir(parents=True, exist_ok=True)
    rows_html = []
    written = 0
    for view in views:
        rp = args.ref_shots / f"{view}.png"
        zp = args.zig_shots / f"{view}.rgba"
        if not rp.is_file() or not zp.is_file():
            continue
        ref = Image.open(rp).convert("RGB")
        zig = load_zig_rgba(zp)
        out_png = args.out / f"{view}.png"
        diffs = report.get(view, [])
        render_sheet(view, ref, zig, ref_elems.get(view, []), zig_elems.get(view, []), diffs, out_png)
        written += 1
        rows_html.append(
            f"<tr><td><a href='{html.escape(view)}.png'>{html.escape(view)}</a></td>"
            f"<td>{len(diffs)}</td></tr>"
        )
    index = args.out / "index.html"
    index.write_text(
        "<!doctype html><meta charset='utf-8'><title>Dinosaur Park UI diff</title>"
        "<style>body{font:14px system-ui,sans-serif;margin:24px}td,th{border:1px solid #cbd2ce;padding:4px 10px}table{border-collapse:collapse}</style>"
        f"<h1>UI diff contact sheets ({written} views)</h1>"
        "<table><tr><th>View</th><th>Diffs</th></tr>" + "".join(rows_html) + "</table>",
        encoding="utf-8",
    )
    print(f"wrote {written} contact sheets and {index}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
