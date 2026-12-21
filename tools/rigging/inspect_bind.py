"""Draw a fresh rest binding from a fitted or installed GLB without exporting it.

uv run --offline --with numpy --with scipy --with pillow python tools/rigging/inspect_bind.py \
    ankylosaur assets/models/ankylosaur.glb review.png [--joint jaw]
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import fit
import rig

# One swatch per segment in skeleton order. Alternate warm and cool along chains.
COLORS = np.array([
    (51, 143, 137), (207, 134, 53), (76, 109, 166), (171, 83, 74), (119, 166, 84),
    (139, 93, 166), (230, 166, 70), (81, 136, 188), (213, 81, 85),
    (179, 85, 46), (99, 101, 176), (236, 175, 50),
    (152, 177, 75), (161, 74, 128), (44, 161, 184),
    (191, 93, 136), (103, 147, 63), (117, 81, 160),
    (63, 96, 146), (220, 111, 65), (77, 180, 131),
])
INK = "#182f39"
PAPER = "#faf6eb"


def heat(weight):
    return np.array([36, 56, 86]) + weight * np.array([219, 141, -21])


def panel(draw, box, axes, v, faces, colors, segments, focus, soles):
    """Orthographic preview. Paint distant triangles first, then all bones."""
    left, top, width, height = box
    points = v[:, axes]
    scale = min((width - 36) / np.ptp(points[:, 0]), (height - 36) / np.ptp(points[:, 1]))
    origin = (points.min(0) + points.max(0)) / 2

    def project(p):
        return np.rint((p[..., axes] - origin) * [scale, -scale] + [left + width / 2, top + height / 2]).astype(int)

    triangles = project(v)[faces].reshape(-1, 6).tolist()
    depth = (-v[faces, 0] if axes[0] == 2 else v[faces, 2]).mean(1)
    paint = colors[faces].mean(1).round().astype(int).tolist()
    for i in depth.argsort():
        draw.polygon(triangles[i], fill=tuple(paint[i]))
    lines = project(np.array(segments)).reshape(-1, 4).tolist()
    for i in sorted(range(len(lines)), key=lambda i: i == focus):
        line = lines[i]
        draw.line(line, INK, 6)
        draw.line(line, "#ffcc39" if i == focus else PAPER, 2)
    for x, y, _, _ in lines:
        draw.ellipse((x - 5, y - 5, x + 5, y + 5), PAPER, INK, 2)
    for x, y in project(soles):
        draw.ellipse((x - 6, y - 6, x + 6, y + 6), "#ffcc39", INK, 2)


def sheet(model, source, joint=None):
    doc, v, _, _, indices, _ = rig.read_mesh(source)
    if "skins" in doc and doc["materials"][0].get("name") != model:
        raise ValueError(f"Rigged input does not match {model}")
    if doc["asset"].get("generator") == "Dinosaur Park fit.py" and doc["nodes"][0]["name"] != rig.FILES[model]:
        raise ValueError(f"Fitted input does not match {model}")
    if model in rig.HIDE and doc["asset"].get("extras", {}).get("hide") != "calmed":
        raise ValueError("Inspect the calmed GLB after binding this source")
    v[:, 1] -= v[:, 1].min()
    samples = list(fit.foot_samples(model, v))
    fit.report_feet(model, samples)
    soles = np.array([[xz[0], 0, xz[1]] for _, _, _, xz in samples if xz is not None])
    soles = v.min(0) + soles * np.ptp(v, axis=0)
    joints, segments, _, center, ids, weights = rig.bind_rest(model, v, indices)
    v += center
    names = list(joints)
    if joint and joint not in joints:
        raise ValueError(f"Unknown joint {joint}. Choose from {', '.join(names)}")
    focus = names.index(joint) if joint else None
    if joint:
        strength = np.where(ids == focus, weights, 0).sum(1, keepdims=True)
        colors = heat(strength)
    else:
        colors = (COLORS[ids] * weights[:, :, None]).sum(1)
    image = Image.new("RGB", (1500, 780), PAPER)
    draw = ImageDraw.Draw(image)
    title = ImageFont.load_default(size=32)
    label = ImageFont.load_default(size=20)
    draw.text((30, 21), rig.FILES[model] + "   /   Rest binding", INK, title)
    draw.text((30, 79), "SIDE     +Z right", INK, label)
    draw.text((1010, 79), "FRONT     +X right", INK, label)
    draw.text((1010, 32), "Gold dots mark low vertex medians", INK, label)
    faces = indices.reshape(-1, 3)
    panel(draw, (12, 110, 970, 450), [2, 1], v, faces, colors, segments, focus, soles)
    panel(draw, (992, 110, 496, 450), [0, 1], v, faces, colors, segments, focus, soles)
    draw.line((30, 582, 1470, 582), INK, 2)
    if joint:
        draw.text((30, 610), joint + "   /   skin weight", INK, title)
        for i in range(11):
            x = 30 + i * 130
            color = heat(i / 10)
            draw.rectangle((x, 673, x + 125, 701), tuple(color.astype(int)))
            draw.text((x, 710), f"{i * 10}%", INK, label)
    else:
        for i, name in enumerate(names):
            x, y = 30 + (i % 7) * 207, 610 + (i // 7) * 50
            draw.rectangle((x, y, x + 24, y + 24), tuple(COLORS[i]))
            draw.text((x + 32, y), name, INK, label)
    return image


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", choices=rig.FILES)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--joint", help="isolate one joint's weight")
    args = parser.parse_args()
    if args.output.suffix.lower() != ".png":
        parser.error("output must be a PNG")
    try:
        image = sheet(args.model, args.source, args.joint)
        with args.output.open("xb") as out:
            image.save(out, format="PNG")
    except (OSError, ValueError) as error:
        parser.error(str(error))
