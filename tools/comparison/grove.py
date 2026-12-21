"""Convert grove.zig's 11 planted trees into a viewer shot list."""

import argparse
import json
import sys


def cameras(lines, quality):
    expected = {f"{family}{index}" for family in ("conifer", "broadleaf", "cycad", "giant")
                for index in range(2 if family == "cycad" else 3)}
    for line in lines:
        if not line.startswith("GROVE "):
            continue
        _, name, *values = line.split()
        expected.remove(name)
        x, y, z, width, height, yaw = map(float, values)
        framing = max(height, width)
        for view, level, distance, azimuth, tilt in (
            ("portrait", 0.48, framing * 1.23, 0.55, 0.16),
            ("ground", 0.52, framing * 0.87, yaw + 2.35, -0.31),
            ("management", 0.39, 55, 0.25, 0.84),
        ):
            yield dict(name=f"{name}-{view}", quality=quality, light_time=0.35,
                       fov=55, camera=[x, y + level * height, z, distance, azimuth, tilt])
    if expected:
        raise ValueError(f"Missing grove records for {sorted(expected)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--quality", default="high", choices=("high", "ultra", "medium", "low"))
    json.dump(list(cameras(sys.stdin, parser.parse_args().quality)), sys.stdout, indent=2)
