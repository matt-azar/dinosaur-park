"""Extract the authored Summit Run into standalone terrain and herd data.

This authoring tool is optional. The game and its build use only the two
adjacent output files. A later island can be edited in the native editor.
"""
import argparse
import base64
import json
from pathlib import Path
import struct

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "assets" / "parks" / "mission_summit.json"
N = 192


def extract(document):
    src = json.loads(document.read_bytes())
    heights = base64.b64decode(src["terrain"], validate=True)
    trees = base64.b64decode(src["map"]["tree"], validate=True)
    if len(heights) != (N + 1)**2 * 4 or len(trees) != N**2 or max(trees) > 2:
        raise ValueError("Unexpected Summit terrain")
    if any(base64.b64decode(src["map"]["rock"], validate=True)):
        raise ValueError("This island contains additional scenery")
    terrain = b"SUM1" + struct.pack("<I", N) + heights + trees

    dino_keys = ("number species male x z heading home age build pace "
                 "life_factor hunger thirst comfort band breed_t wins kills")
    stock_keys = ("kind x z heading male born age growth health breed_t number "
                  "anchor_x anchor_z hunger thirst band life mother wins")
    dinosaurs = [{k: d[k] for k in dino_keys.split()} for d in src["dinosaurs"]]
    animals = [dict(zip(stock_keys.split(), row, strict=True))
               for row in src["livestock"]["animals"]]
    for a in animals:
        if a.pop("mother") != -1 or a.pop("growth") != 1 or a.pop("health") != 1:
            raise ValueError("Unexpected juvenile or injured livestock")
        a["male"], a["born"] = bool(a["male"]), bool(a["born"])
    if len(dinosaurs) != 100 or len(animals) != 33:
        raise ValueError("Unexpected Summit population")
    lines = ['{"dinosaurs":[']
    for group in [dinosaurs, animals]:
        if group is animals:
            lines.append('],"livestock":[')
        lines.append(",\n".join(json.dumps(row, separators=(",", ":")) for row in group))
    lines.append('],"counter":%d}\n' % src["livestock"]["counter"])
    return {"summit.land": terrain, "summit.json": "\n".join(lines).encode()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=SOURCE)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    for name, content in extract(args.source).items():
        path = HERE / name
        if args.write:
            path.write_bytes(content)
        elif path.read_bytes() != content:
            raise SystemExit(f"{name} differs from the authored island")
        print(f"{name} {len(content):,} bytes")


if __name__ == "__main__":
    main()
