#!/usr/bin/env python3
"""Build the standalone title's credit pages and the matching package notices."""
import argparse
from pathlib import Path

LICENSES = Path(__file__).resolve().parents[2] / "assets" / "licenses"
CHAPTERS = ("Dinosaur Park", "Dinosaur models", "Ground textures", "People", "Voices", "Ask Dave",
            "Fonts", "Native library", "CC BY 3.0", "CC BY-SA 3.0", "CC BY-SA 4.0")


def pages():
    # The asset credits and the Zig runtime notices are shared by both editions.
    text = (LICENSES / "credits.txt").read_text(encoding="utf-8")
    names = [line[3:] for line in text.splitlines() if line.startswith("## ")]
    if tuple(names) != CHAPTERS:
        raise ValueError("Check the standalone credits against the source headings")
    # Keep Clay's zlib license with the other runtime notices in the
    # existing twelve-section viewer, including in the Web package.
    clay = (Path(__file__).resolve().parents[2] / "src/ui/clay/LICENSE").read_text(encoding="utf-8")
    if not clay.strip():
        raise ValueError("Missing Clay license")
    marker = "## CC BY 3.0"
    text = text.replace(marker, f"Clay 0.14, UI layout\nhttps://github.com/nicbarker/clay\n\n{clay.rstrip()}\n\n{marker}", 1)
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
