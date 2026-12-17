#!/usr/bin/env python3
"""Bake the headless hit meshes from the same GLBs the park displays.

Run python3 engine/data/targets.py after changing the skins, clips or geometry.
Use --check to compare the embedded pack. No editor or graphics device is needed.
"""
from pathlib import Path
import argparse
import json
import struct
import zlib

from models import encode, glb, source

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUTPUT = HERE / "targets.dpt"


def geometry(data):
    """Keep the normal GLB reader and skin weights, with no texture data."""
    meta, binary = glb(data)
    body = bytearray(binary)
    for name in ("images", "textures", "materials", "samplers"):
        meta.pop(name, None)
    for mesh in meta["meshes"]:
        for part in mesh["primitives"]:
            part.pop("material", None)
            # These two arrays carry no collision data. A constant allows
            # DEFLATE to collapse them without a second mesh layout. Keep
            # TEXCOORD_1, which gives each flight vertex its wing weight.
            for name, value in (("NORMAL", (0, 1, 0)), ("TEXCOORD_0", (0, 0))):
                acc = meta["accessors"][part["attributes"][name]]
                view = meta["bufferViews"][acc["bufferView"]]
                sample = struct.pack("<" + "f" * len(value), *value)
                if acc["componentType"] != 5126 or view.get("byteStride", len(sample)) != len(sample):
                    raise ValueError(f"Unsupported {name} stride")
                start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
                blob = sample * acc["count"]
                if start + len(blob) > len(body):
                    raise ValueError(f"Invalid {name} range")
                body[start:start + len(blob)] = blob
    return encode(meta, body)


def build():
    species = json.loads((HERE / "game.json").read_bytes())["species"]
    models = {s["model"] for s in species}
    paths = {m: ROOT / "assets/models" / (m + ".glb") for m in models}
    paths["flight"] = ROOT / "assets/standalone/wildlife/pterosaur_flight.glb"
    out = bytearray(b"DPT1")
    for name in sorted(paths):
        plain = geometry(source(paths[name]))
        packed = zlib.compress(plain, 9)
        out += struct.pack("<BII", len(name), len(plain), len(packed)) + name.encode("ascii") + packed
    return out


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    target = build()
    if args.check:
        if target != OUTPUT.read_bytes():
            raise SystemExit("The hit geometry needs rebuilding.")
    else:
        OUTPUT.write_bytes(target)
    print(f"{OUTPUT.name} {len(target):,} bytes")
