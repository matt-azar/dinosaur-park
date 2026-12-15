"""Bake the path furnishings. Run from the project root (see README.md)."""
import json
import random
import subprocess
import sys
from math import cos, hypot, sin, tau
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path("assets/environment")
# Stay inside the original furniture slots, aligned to whole JPEG blocks so
# an incremental bake never recompresses the bench or the other neighbors.
OFFSET = {"bin": 272, "lamp": 544, "bollard": 0}
TEAL, EDGE, BRASS, LINER, STONE, SAGE, PANEL = range(7)
STUD = SAGE  # The bin has no roof, so its hoop uses the same strip.


def paint(name):
    """Upper half wraps the feature band. Lower half holds six finish samples."""
    image = Image.new("RGB", (240, 256))
    draw = ImageDraw.Draw(image)
    rng = random.Random(31)

    def strokes(x, y, width, height, colors):
        draw.rectangle((x, y, x + width - 1, y + height - 1), colors[0])
        for _ in range(width // 2):
            u = rng.randrange(x, x + width - 5)
            v = rng.randrange(y, y + height - 24)
            end = min(y + height - 1, v + rng.randrange(24, 95))
            draw.polygon([(u, v), (u + 5, v + 12), (u + 3, end), (u + 1, end - 6)],
                         rng.choice(colors[1:]))

    for i, colors in enumerate([
        ("#285552", "#32635a", "#1e4a48"), ("#3f7f6d", "#578e78", "#367062"),
        ("#b0893f", "#d7b76e", "#96713a"), ("#292631", "#373340", "#241f26"),
        ("#c5b99f", "#d3c4a2", "#ada597"), ("#708574", "#7f927a", "#617868"),
    ]):
        strokes(i * 40, 128, 40, 128, colors)

    if name == "bollard":
        strokes(0, 0, 240, 128, ("#c68a2e", "#d39b3d", "#bb802c"))
        for x in range(-54, 241, 58):
            draw.polygon([(x, 127), (x + 29, 127), (x + 77, 0), (x + 48, 0)], "#2b231d")
    elif name == "lamp":
        for x in range(0, 240, 80):
            strokes(x, 0, 80, 128, ("#eedba9", "#f3e7cb", "#e7d3a1"))
            draw.rectangle((x, 0, x + 79, 127), outline="#ae793a", width=7)
            draw.line([(x + 6, 38), (x + 40, 9), (x + 73, 38)], "#b0893f", 3)
            draw.line([(x + 6, 38), (x + 40, 72), (x + 73, 38)], "#b0893f", 3)
            draw.ellipse((x + 33, 31, x + 47, 45), fill="#d9902e", outline="#b0893f", width=2)
    else:
        # A brass fastener through each stave on the top hoop.
        strokes(200, 128, 40, 128, ("#285552", "#32635a", "#1e4a48"))
        draw.ellipse((215, 166, 225, 218), fill="#b0893f", outline="#292631", width=2)
        draw.ellipse((218, 178, 222, 206), fill="#d7b76e")
        for x in range(0, 240, 40):
            strokes(x, 0, 40, 128, (rng.choice(["#865b3b", "#785238", "#916442"]),
                                     "#ab7b52", "#664531"))
            draw.line((x + 3, 0, x + 3, 127), "#bd8c61", 3)
            draw.rectangle((x + 36, 0, x + 39, 127), "#503728")
    return image


class Profile:
    """Turn a section from the foot up and back down the inside, in meters."""

    def __init__(self, name, width, height):
        self.name = name
        self.scale = (width, height, width)
        self.vertices = []
        self.near = []
        self.far = []

    def strip(self, finish, face, sides):
        # Inset samples from neighboring colors. Wrap the warning band once
        # around the whole post, or fit one slat or glass pane to each face.
        if finish != PANEL:
            return finish * 40 + 6, finish * 40 + 34, 248, 136
        if self.name == "bollard":
            return 4 + face * 232 / sides, 4 + (face + 1) * 232 / sides, 122, 5
        width = 40 if self.name == "bin" else 80
        left = face * width % 240
        return left + 1, left + width - 1, 122, 5

    def turn(self, sides, start, bands, *, flat=False, far=False, rake=None):
        indices = self.far if far else self.near
        r, y = start
        for radius, top, finish in bands:
            dr, dy = radius - r, top - y
            length = hypot(dr, dy)
            for i in range(sides):
                left, right, low, high = self.strip(finish, i, sides)
                base = len(self.vertices)
                for j, (size, h, u, v) in enumerate([(r, y, left, low), (radius, top, left, high),
                                                     (radius, top, right, high), (r, y, right, low)]):
                    a = tau * (i + (j >= 2) - 0.5) / sides
                    b = tau * i / sides if flat else a
                    x, z = sin(a) * size, cos(a) * size
                    if rake is not None:
                        # The bars run parallel to the sloped edges of the glass.
                        offset = .12 + .05 * (h - 2.59) / .38
                        x += offset * sin(rake)
                        z += offset * cos(rake)
                    pos = (x, h, z)
                    normal = (sin(b) * dy / length, -dr / length, cos(b) * dy / length)
                    if rake is not None:
                        normal = (normal[0], -cos(b - rake) * .05 / .38, normal[2])
                    # Building stretches the unit cube back to its installed size.
                    n = [x * s for x, s in zip(normal, self.scale)]
                    row = [x / s for x, s in zip(pos, self.scale)] + [x / hypot(*n) for x in n]
                    pixels = 256 if self.name == "bollard" else 1056
                    uv = [(OFFSET[self.name] + u) / pixels, v / pixels]
                    self.vertices.append([round(x, 6) for x in row + uv])
                if radius:
                    indices.extend((base, base + 1, base + 2))
                if r:
                    indices.extend((base, base + 2, base + 3))
            r, y = radius, top

    def save(self, stage):
        name = self.name
        data = dict(vertices=self.vertices, indices=self.near, tree=False)
        if name == "bollard":
            data.update(texture=name, shader="rifle")
        else:
            data.update(texture="furniture", lod=self.far, error=0.055)
        (stage / (name + ".json")).write_text(json.dumps(data, separators=(",", ":")))
        print(name, len(self.near) // 3, "near,", len(self.far) // 3, "far")


def bollard():
    m = Profile("bollard", 1, 1)
    m.turn(4, (.288, 0), [(.288, .054, STONE), (.265, .072, STONE), (0, .072, STONE)], flat=True)
    m.turn(16, (.166, .071), [
        (.166, .10, TEAL), (.128, .116, EDGE), (.12, .14, BRASS),
        (.112, .602, TEAL), (.126, .614, EDGE), (.126, .642, TEAL), (.115, .65, BRASS),
        (.115, .822, PANEL), (.128, .83, BRASS), (.128, .85, TEAL), (.116, .862, EDGE),
        (.104, .90, TEAL), (.078, .928, TEAL), (.043, .945, TEAL), (0, .95, TEAL)])
    return m


def lamp():
    m = Profile("lamp", .4, 3.2)
    m.turn(8, (.19, 0), [(.19, .14, STONE), (.16, .17, STONE), (0, .17, STONE)], flat=True)
    m.turn(12, (.14, .169), [
        (.14, .20, TEAL), (.117, .22, EDGE), (.11, .24, BRASS), (.095, .54, TEAL),
        (.11, .56, EDGE), (.11, .60, TEAL), (.095, .61, BRASS), (.06, .69, TEAL),
        (.042, 2.38, TEAL), (.064, 2.41, EDGE), (.064, 2.45, BRASS), (.055, 2.47, TEAL), (0, 2.47, TEAL)])
    m.turn(6, (.055, 2.46), [
        (.145, 2.55, TEAL), (.145, 2.58, BRASS), (.12, 2.59, TEAL), (.17, 2.97, PANEL),
        (.2, 2.97, TEAL), (.2, 3, BRASS), (.065, 3.11, SAGE), (.055, 3.12, EDGE),
        (.055, 3.135, TEAL), (.02, 3.14, BRASS), (.036, 3.168, BRASS), (0, 3.2, BRASS)], flat=True)
    for i in range(6):
        a = tau * (i - .5) / 6
        m.turn(4, (.014, 2.575), [(.014, 2.975, TEAL)], flat=True, rake=a)
    m.turn(8, (.19, 0), [(.19, .16, STONE), (.11, .18, STONE), (.095, .61, TEAL),
                         (.06, .69, TEAL), (.045, 2.47, TEAL)], far=True)
    m.turn(6, (.045, 2.47), [(.14, 2.59, BRASS), (.17, 2.97, PANEL), (.2, 3, BRASS),
                             (0, 3.16, SAGE)], far=True, flat=True)
    return m


def litter_bin():
    m = Profile("bin", .56, .94)
    m.turn(18, (.24, 0), [
        (.24, .046, TEAL), (.27, .06, EDGE), (.27, .12, TEAL), (.267, .13, BRASS),
        (.267, .78, PANEL), (.276, .79, EDGE), (.276, .858, STUD), (.28, .865, BRASS),
        (.28, .89, TEAL), (.264, .906, EDGE), (.176, .94, TEAL), (.163, .934, BRASS),
        (.16, .90, TEAL), (.16, .85, LINER), (.238, .80, LINER), (.238, .09, LINER),
        (0, .09, LINER)], flat=True)
    m.turn(18, (.263, .604), [(.274, .61, EDGE), (.274, .665, TEAL), (.263, .67, BRASS)])
    m.turn(12, (.265, 0), [(.265, .12, TEAL), (.265, .79, PANEL), (.277, .89, TEAL),
                            (.165, .94, TEAL), (.163, .89, BRASS), (0, .74, LINER)], far=True)
    return m


def build(stage, only=None):
    atlas = OUT / "furniture.jpg"
    for name, make in (("lamp", lamp), ("bin", litter_bin), ("bollard", bollard)):
        if only and only != name:
            continue
        make().save(stage)
        image = paint(name)
        if name == "bollard":
            tile = Image.new("RGB", (256, 256))
            tile.paste(image)
            tile.save(OUT / "bollard.jpg", quality=95)
        else:
            tile = stage / (name + "-tile.jpg")
            image.save(tile, quality=93)
            result = subprocess.check_output(["jpegtran", "-drop", f"+{OFFSET[name]}+0", tile, atlas])
            atlas.write_bytes(result)


if __name__ == "__main__":
    build(Path(sys.argv[1]))
