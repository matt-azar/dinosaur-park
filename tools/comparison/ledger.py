#!/usr/bin/env python3
"""Check the play evidence against the frozen 0.3.1 inventory."""
import argparse
import csv
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "tests/fixtures"
LEADS = {"unlocated", "different"}
STATES = ("matched", "fixed", "intentional", "partial", "regressed", "blocked")
OPEN = set(STATES[3:]) | {"unreviewed"}
COLUMNS = ("id", "route", "feature", "reference", "standalone", "inventory", "check",
           "outcome", "observed_godot", "observed_zig", "difference")


def read(path, width):
    with path.open(encoding="utf-8") as f:
        for line_number, text in enumerate(f, 1):
            fields = text.rstrip("\n").split("|")
            if len(fields) != width or any(not k.strip() or k != k.strip() for k in fields):
                raise SystemExit(f"{path}:{line_number} needs {width} nonempty trimmed fields")
            yield fields


def inventory():
    routes = [r["id"] for r in json.loads((FIXTURES / "parity.json").read_text())["routes"]]
    rows = {}
    for path in sorted((FIXTURES / "parity").glob("*.psv")):
        for row in read(path, 7):
            key, route = row[:2]
            if key in rows or route not in routes:
                raise SystemExit(f"{path}:{key} duplicate case or invalid route")
            rows[key] = row + ["unreviewed", "", "", ""]
    if (len(rows), len(set(routes)), sum(r[5] in LEADS for r in rows.values())) != (647, 12, 71):
        raise SystemExit("The baseline must contain 647 cases in 12 routes and 71 leads")
    return routes, rows


def results(folder=FIXTURES / "comparison"):
    routes, rows = inventory()
    for path in sorted(folder.glob("*.psv")):
        if path.stem not in routes:
            raise SystemExit(f"Unknown route {path.stem}")
        for case, state, old, new, difference in read(path, 5):
            row = rows.get(case)
            if not row or row[1] != path.stem or row[7] != "unreviewed":
                raise SystemExit(f"{path}:{case} unknown, misplaced or repeated")
            if state not in STATES:
                raise SystemExit(f"{case} unknown outcome {state}")
            if old == new or min(len(old), len(new)) < 20:
                raise SystemExit(f"{case} needs separate observations for the two engines")
            row[7:] = [state, old, new, difference]
    return routes, list(rows.values())


def report(routes, rows):
    print(f"{'Route':<20} {'observed':>8} {'leads':>6}", *(f"{s:>11}" for s in STATES))
    for route in routes + ["Total"]:
        group = [r for r in rows if route == "Total" or r[1] == route]
        leads = [r for r in group if r[5] in LEADS]
        counts = Counter(r[7] for r in group)
        def coverage(cases):
            return f"{sum(r[7] != 'unreviewed' for r in cases)}/{len(cases)}"
        print(f"{route:<20} {coverage(group):>8} {coverage(leads):>6}", *(f"{counts[s]:11}" for s in STATES))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv", type=Path, help="Write a joined case inventory with both observations")
    parser.add_argument("--require-complete", action="store_true", help="Require evidence for every case including open differences")
    parser.add_argument("--require-resolved", action="store_true", help="Also fail on partial, regressed or blocked cases")
    parser.add_argument("--list-open", action="store_true")
    args = parser.parse_args()
    routes, rows = results()
    report(routes, rows)
    if args.csv:
        with args.csv.open("w", encoding="utf-8-sig", newline="") as out:
            writer = csv.writer(out)
            writer.writerow(COLUMNS)
            writer.writerows(rows)
    unresolved = [r for r in rows if r[7] in OPEN]
    if args.list_open:
        for r in unresolved:
            print(f"{r[1]} {r[0]} {r[7]}  {r[-1] or r[6]}")
    if args.require_complete and any(r[7] == "unreviewed" for r in rows):
        raise SystemExit("Missing observations")
    if args.require_resolved and unresolved:
        raise SystemExit(f"{len(unresolved)} cases have open differences")


if __name__ == "__main__":
    main()
