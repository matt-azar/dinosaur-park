#!/usr/bin/env python3
"""Convert a Godot 0.3 park or reserve save with the game's own converter.

The rules live only in src/import_park.zig, which the Load park window also
uses. This wrapper keeps the old command line: build the helper with
`zig build importer` and pass it with --helper.
"""
import argparse
from pathlib import Path
import subprocess


def convert(source, destination, helper, slot=None):
    if slot:
        if not destination.is_dir():
            raise ValueError("provide an existing profile directory")
        command = [helper, source, destination, slot]
    else:
        if destination.exists():
            raise ValueError("destination already exists")
        command = [helper, source, destination]
    if not source.is_file():
        raise ValueError("expected a regular source file")
    subprocess.run(command, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    parser.add_argument("--helper", type=Path, default=Path(__file__).with_name("import-park"))
    parser.add_argument("--slot", help="create a named manual slot in the destination profile directory")
    args = parser.parse_args()
    try:
        convert(args.source, args.destination, args.helper.resolve(), args.slot)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Import failed. {error}\n")
