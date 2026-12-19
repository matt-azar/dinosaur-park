#!/usr/bin/env python3
"""Validate tests/fixtures/paritydiff/mechanics.tsv schema, uniqueness, and cited paths."""
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
MECHANICS = ROOT / "tests/fixtures/paritydiff/mechanics.tsv"
HEADER = "id\tarea\tmechanic\tref031\tzig\tobservable\tprobe"
PROBES = frozenset(("static", "enum", "scenario", "trace", "still", "listen"))
ZIG_PATH = re.compile(r"\b(?:src|data|assets|tests|tools)/[A-Za-z0-9_./-]+\.(?:zig|json|gd|md|tsv)\b")
REF_PATH = re.compile(r"\b(?:scripts|native|assets)/[A-Za-z0-9_./-]+\.(?:gd|zig|json)\b")
REF_COMMIT = "0ac406c5bd0d88c787d1358f7cb7009fa8d166b1"


def check(path: Path = MECHANICS, ref_commit: str = REF_COMMIT) -> list[str]:
    errors: list[str] = []
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != HEADER:
        return [f"invalid header: {lines[0] if lines else '<empty>'!r}"]
    seen: set[str] = set()
    ref_cache: dict[str, bool] = {}
    for lineno, line in enumerate(lines[1:], 2):
        cols = line.split("\t")
        if len(cols) != 7:
            errors.append(f"line {lineno}: expected 7 columns, got {len(cols)}")
            continue
        mid, area, mech, ref, zig, obs, probe = cols
        for name, val in zip(HEADER.split("\t"), cols):
            if not val or val != val.strip():
                errors.append(f"line {lineno} ({mid}): empty or padded {name}")
        if mid in seen:
            errors.append(f"line {lineno}: duplicate id {mid}")
        seen.add(mid)
        if probe not in PROBES:
            errors.append(f"line {lineno} ({mid}): invalid probe {probe!r}")
        for p in ZIG_PATH.findall(zig):
            if not (ROOT / p).exists():
                errors.append(f"line {lineno} ({mid}): missing zig path {p}")
        for p in REF_PATH.findall(ref):
            if p not in ref_cache:
                rc = subprocess.run(
                    ["git", "-C", str(ROOT), "cat-file", "-e", f"{ref_commit}:{p}"],
                    stderr=subprocess.DEVNULL,
                ).returncode
                ref_cache[p] = rc == 0
            if not ref_cache[p]:
                errors.append(f"line {lineno} ({mid}): missing ref031 path {p}")
    return errors


def main() -> int:
    errors = check()
    if errors:
        for e in errors:
            print(e, file=sys.stderr)
        print(f"INVENTORY FAIL ({len(errors)} errors)", file=sys.stderr)
        return 1
    rows = len(MECHANICS.read_text(encoding="utf-8").splitlines()) - 1
    print(f"INVENTORY OK ({rows} mechanics)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
