#!/usr/bin/env python3
"""Build an opt-in headless comparison without installing an extra game target.

The probe can import src/game/... as well as park and content. Building uses
the selected checkout, including local changes. Source files stay untouched.
"""

import argparse
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def build(probe, binary, optimize="ReleaseSafe", *, audio=False):
    """Link a probe with the game's normal simulator dependencies."""
    binary = Path(binary).resolve()
    source = Path(probe).resolve(strict=True)
    binary.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="park-probe-") as scratch:
        root = Path(scratch)
        (root / "src").symlink_to(ROOT / "src", target_is_directory=True)
        (root / source.name).symlink_to(source)
        extra = ["-lc", "-lSDL3"] if audio else []
        subprocess.run([
            "zig", "build-exe", "-j3", *extra, "-O", optimize, "--dep", "park",
            "--dep", "content", f"-Mroot={root / source.name}",
            "-O", optimize, "-Mpark=src/kernels/standalone.zig",
            "-O", optimize, "-Mcontent=data/root.zig",
            f"-femit-bin={binary}",
        ], cwd=ROOT, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("binary", type=Path)
    parser.add_argument("-O", choices=["Debug", "ReleaseSafe", "ReleaseFast", "ReleaseSmall"],
                        default="ReleaseSafe")
    parser.add_argument("--audio", action="store_true", help="Link the SDL3 host and Vorbis loader for listen.zig")
    args = parser.parse_args()
    build(args.source, args.binary, args.O, audio=args.audio)


if __name__ == "__main__":
    main()
