#!/usr/bin/env python3
"""Build the viewer's shader stages and print their Zig declarations."""
import argparse
from pathlib import Path
import re
import subprocess

SOURCE = Path(__file__).resolve().parent
# Zig name, source, uniforms plus storage buffers, texture/sampler pairs.
STAGES = (
    ("park_vertex", "park.vert", 2, 1),
    ("park_fragment", "park.frag", 1, 3),
    ("model_vertex", "model.vert", 4, 0),
    ("model_fragment", "model.frag", 3, 4),
    ("rigid_fragment", "model.frag", 2, 1),
    ("canopy_fragment", "model.frag", 2, 1),
    ("post_vertex", "post.vert", 0, 0),
    ("post_fragment", "post.frag", 1, 1),
    ("ground_fragment", "park.frag", 2, 3),
    ("low_ground_fragment", "park.frag", 1, 1),
    ("shadow_vertex", "model.vert", 4, 0),
    ("shadow_fragment", "shadow.frag", 1, 1),
)


def metal_source(spv, buffers, samplers):
    # Binding numbers come from GLSL. Automatic assignment can silently swap
    # the shadow sampler with albedo or collide with the two camera uniforms.
    out = spv.with_suffix(".metal")
    subprocess.run(["spirv-cross", spv, "--msl", "--msl-version", "20100",
                    "--msl-decoration-binding", "--output", out], check=True)
    text = out.read_text(encoding="utf-8")
    if not re.search(r"^(vertex|fragment) \w+ main0\(", text, re.M):
        raise SystemExit(f"{out.name} has no main0 entry point")
    for kind, count in (("buffer", buffers), ("texture", samplers), ("sampler", samplers)):
        slots = re.findall(rf"\[\[{kind}\((\d+)\)\]\]", text)
        if sorted(map(int, slots)) != list(range(count)):
            raise SystemExit(f"{out.name} has inconsistent {kind} bindings {slots}")
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--metal", action="store_true")
    args = parser.parse_args()
    for name, filename, buffers, samplers in STAGES:
        defines = ["-DPARK_METAL"] if args.metal else []
        if filename == "model.vert":
            defines.append("-DPACKED_JOINTS")
        if name == "shadow_vertex":
            defines.append("-DSHADOW_PASS")
        if name == "ground_fragment":
            defines.append("-DRECEIVE_SHADOWS")
        if name == "low_ground_fragment":
            defines.append("-DLOW_GROUND")
        if name == "rigid_fragment":
            defines.append("-DLOW_RIGID")
        if name == "canopy_fragment":
            defines.append("-DLOW_CANOPY")
        output = args.directory / f"{name}.spv"
        subprocess.run(["glslc", "-O", "-Werror", *defines, SOURCE / filename,
                        "-o", output], check=True)
        if args.metal:
            output = metal_source(output, buffers, samplers)
        print(f'pub const {name} align(4) = @embedFile("{output.name}").*;')


if __name__ == "__main__":
    main()
