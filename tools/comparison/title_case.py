#!/usr/bin/env python3
"""Reproduce Godot 4.7 String.to_lower for player save names.

Only the comparison uses Godot. The shipping game uses a small sorted list
of runs of equal deltas. Verify the compression against every Unicode scalar.
"""
from pathlib import Path
import argparse
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / 'src/saves/title_case.zig'
PROBE = """extends SceneTree
func _init() -> void:
    for i in range(1,0x110000):
        if i >= 0xd800 and i < 0xe000:
            continue
        var low := String.chr(i).to_lower().unicode_at(0)
        if low != i:
            print(i," ",low)
    quit()
"""


def mapping():
    with tempfile.TemporaryDirectory(prefix="park-titles-") as directory:
        script = Path(directory) / "titles.gd"
        script.write_text(PROBE)
        result = subprocess.check_output(
            ["godot", "--headless", "--script", str(script)], text=True, cwd=directory)
    pairs = {int(a): int(b) for a, b in re.findall(r'^(\d+) (\d+)$', result, re.M)}
    if len(pairs) != 1488 or "Godot Engine v4.7." not in result:
        raise SystemExit("Expected the 0.3.1 reference runtime, Godot 4.7")
    return pairs


def table(pairs):
    runs = []
    for upper, lower in sorted(pairs.items()):
        d = lower - upper
        if runs:
            first, last, step, offset = runs[-1]
            gap = upper - last
            if d == offset and (step == gap or (first == last and gap == 2)):
                runs[-1] = first, upper, gap, d
                continue
        runs.append((upper, upper, 1, d))
    decoded = {i: i + d for first, last, step, d in runs for i in range(first, last + 1, step)}
    if decoded != pairs:
        raise AssertionError("Title mapping changed during compression")
    lines = ["// Generated with tools/comparison/title_case.py from Godot 4.7 String.to_lower.",
             "// Each run contains first, last (inclusive), step and code point offset.",
             "pub const runs = [_][4]i32{"]
    lines.extend("    .{ 0x%x, 0x%x, %d, %d }," % r for r in runs)
    return "\n".join([*lines, "};", ""])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    data = table(mapping())
    if args.check:
        if OUTPUT.read_text() != data:
            raise SystemExit("Save title mapping does not match the original")
    else:
        OUTPUT.write_text(data)
    print("Verified 1,488 lowercase pairs and remaining unchanged scalars")
