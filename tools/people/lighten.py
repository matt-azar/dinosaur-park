"""Lighten the owner's skin and hair in his color picture (Matt, 2026-12-12:
"make his skin and hair slightly lighter").

    uv run --with numpy --with pillow python tools/people/lighten.py assets/people/owner_park.glb [--look OUT.png]

Reads the bound GLB (positions, UVs, skin) to find which texels belong to his
head, neck, arms and hands, then in those texels only: skin-colored ones are
lifted a little, and the dark hair on top of his head more. Clothes elsewhere
(the chinos and leather share the skin's hue) are untouched. Writes
<name>_0.jpg in place, so run it once per new color picture: the GLB records
nothing, owner.py writes a fresh picture when it binds again.
"""
import json
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw

SKIN_LIFT = 1.13      # value times this
SKIN_SAT = 0.88       # saturation times this
HAIR_LIFT = 1.7       # value of dark hair times this, plus HAIR_ADD
HAIR_ADD = 0.05
HAIR_DARK = 0.36      # hair is what is darker than this on top of his head
HEAD = {"Head", "neck_01"}
ARM = ("upperarm", "lowerarm", "hand", "index", "middle", "pinky", "ring", "thumb")


def accessor(j, blob, i):
    a = j["accessors"][i]
    v = j["bufferViews"][a["bufferView"]]
    comp = {5126: np.float32, 5125: np.uint32, 5123: np.uint16, 5121: np.uint8}[a["componentType"]]
    n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    off = v.get("byteOffset", 0) + a.get("byteOffset", 0)
    arr = np.frombuffer(blob, comp, a["count"] * n, off)
    return arr.reshape(a["count"], n) if n > 1 else arr


def main():
    src = sys.argv[1]
    look = sys.argv[sys.argv.index("--look") + 1] if "--look" in sys.argv else None
    b = open(src, "rb").read()
    jl = struct.unpack("<I", b[12:16])[0]
    j = json.loads(b[20:20 + jl])
    blob = b[20 + jl + 8:]
    prim = j["meshes"][0]["primitives"][0]
    at = prim["attributes"]
    pos = accessor(j, blob, at["POSITION"])
    uv = accessor(j, blob, at["TEXCOORD_0"])
    jn = accessor(j, blob, at["JOINTS_0"])
    wt = accessor(j, blob, at["WEIGHTS_0"])
    idx = accessor(j, blob, prim["indices"]).reshape(-1, 3)
    names = [j["nodes"][k]["name"] for k in j["skins"][0]["joints"]]
    top = jn[np.arange(len(jn)), np.argmax(wt, axis=1)]
    kind = np.zeros(len(pos), np.uint8)   # 0 other, 1 arm, 2 head
    for v, t in enumerate(top):
        nm = names[t]
        if nm in HEAD:
            kind[v] = 2
        elif nm.startswith(ARM):
            kind[v] = 1
    # Height: Y up in glTF. Hair is the top of the head above the brow.
    up = pos[:, 1]
    head_v = kind == 2
    h0, h1 = up[head_v].min(), up[head_v].max()
    brow = h0 + (h1 - h0) * 0.62

    pic = src[:-4] + "_0.jpg"
    im = Image.open(pic).convert("RGB")
    w, h = im.size
    region = Image.new("L", (w, h), 0)   # 1 arm, 2 head, 3 top of head
    dr = ImageDraw.Draw(region)
    for tri in idx:
        k = kind[tri]
        if k.min() == 0:
            continue
        lab = 2 if k.min() == 2 else 1
        if lab == 2 and up[tri].min() > brow:
            lab = 3
        dr.polygon([(float(uv[t][0] * w), float(uv[t][1] * h)) for t in tri], fill=lab)
    lab = np.asarray(region)
    hsv = np.asarray(im.convert("HSV")).astype(np.float32) / 255.0
    hue, sat, val = hsv[..., 0] * 360.0, hsv[..., 1], hsv[..., 2]
    skin = (lab > 0) & ((hue < 45) | (hue > 345)) & (sat > 0.18) & (val > 0.3)
    hair = (lab == 3) & (val < HAIR_DARK)
    out = hsv.copy()
    out[..., 2] = np.where(skin, np.minimum(val * SKIN_LIFT, 1.0), out[..., 2])
    out[..., 1] = np.where(skin, sat * SKIN_SAT, out[..., 1])
    out[..., 2] = np.where(hair, np.minimum(val * HAIR_LIFT + HAIR_ADD, 1.0), out[..., 2])
    res = Image.fromarray((out * 255).round().astype(np.uint8), "HSV").convert("RGB")
    res.save(pic, quality=92)
    print(f"{pic}: skin {int(skin.sum())} texels, hair {int(hair.sum())}")
    if look:
        m = np.zeros((h, w, 3), np.uint8)
        m[skin] = (255, 160, 120)
        m[hair] = (60, 120, 255)
        Image.fromarray(m).save(look)


if __name__ == "__main__":
    main()
