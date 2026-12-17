#!/usr/bin/env python3
"""Build the standalone title's credit pages and the matching package notices."""
import argparse
from pathlib import Path

LICENSES = Path(__file__).resolve().parents[2] / "assets" / "licenses"
CHAPTERS = ("Dinosaur Park", "Dinosaur models", "People", "Voices", "Ask Dave",
            "Fonts", "Native library", "CC BY 3.0", "CC BY-SA 3.0", "CC BY-SA 4.0")


def pages():
    # The asset credits and the Zig runtime notices are shared by both editions.
    # Replace only the two introductions that describe the old host.
    text = (LICENSES / "credits.txt").read_text(encoding="utf-8")
    names = [line[3:] for line in text.splitlines() if line.startswith("## ")]
    if tuple(names) != CHAPTERS:
        raise ValueError("Check the standalone credits against the source headings")
    for old, new in (
        ("We wrote the stories and music, made the sound effects and built the park in Godot.",
         "We wrote the stories and music and made the sound effects for Dinosaur Park."),
        ("We built the simulation with Zig. Our binding uses Godot's GDExtension interface (MIT).",
         "The park simulation and its viewer are written in Zig."),
    ):
        if text.count(old) != 1:
            raise ValueError("Check the introduction in the shared project credits")
        text = text.replace(old, new)
    for heading, source in (("Apache 2.0", "Apache-2.0.txt"), ("CC BY 4.0", "CC-BY-4.0.txt")):
        terms = (LICENSES / source).read_text(encoding="utf-8")
        if not terms.strip():
            raise ValueError(f"Missing license text in {source}")
        text = f"{text.rstrip()}\n\n## {heading}\n\n{terms}"
    return text.encode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    text = pages()
    if not args.check:
        args.output.mkdir(parents=True, exist_ok=True)
    for name in ("credits.txt", "LICENSES.txt"):
        target = args.output / name
        if target.is_file() and target.read_bytes() == text:
            continue
        if args.check:
            parser.error(f"Missing or stale {target}")
        target.write_bytes(text)


if __name__ == "__main__":
    main()
