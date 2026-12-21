#!/usr/bin/env python3
"""Build the standalone title's credit pages and the matching package notices."""
import argparse
from pathlib import Path

LICENSES = Path(__file__).resolve().parents[2] / "assets" / "licenses"
# Only the notices a license requires us to ship, plus the CMU motion
# capture credit Matt asked to keep (2026-12-21).
CHAPTERS = ("Dinosaur models", "Motion capture", "Word list", "Fonts", "Native library")


def pages():
    # The asset credits and the Zig runtime notices are shared by both editions.
    text = (LICENSES / "credits.txt").read_text(encoding="utf-8")
    names = [line[3:] for line in text.splitlines() if line.startswith("## ")]
    if tuple(names) != CHAPTERS:
        raise ValueError("Check the standalone credits against the source headings")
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
