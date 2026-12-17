#!/usr/bin/env python3
"""Inventory Godot checks and start paired, revision-pinned play records."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "tests/fixtures/parity.json"
EVIDENCE = {"state", "input", "picture", "motion", "restart", "sound", "timing"}


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def inventory():
    data = json.loads(MANIFEST.read_text())
    ref = data["reference"]
    if git("rev-parse", "--verify", ref + "^{commit}") != ref:
        raise ValueError("Pin the full reference commit")
    files = set(git("ls-tree", "-r", "--name-only", ref).splitlines())
    scripts = {s[len("scripts/"):-len("_test.gd")] for s in files
               if s.startswith("scripts/") and s.endswith("_test.gd")}
    ids = set()
    owners = Counter()
    for route in data["routes"]:
        key = route["id"]
        if key in ids or not key.replace("-", "").isalnum() or route["priority"] not in (0, 1, 2):
            raise ValueError(f"Duplicate or invalid route {key}")
        ids.add(key)
        for field in ("play", "check", "godot", "tests", "zig", "evidence"):
            if not route[field]:
                raise ValueError(f"Missing {field} for {key}")
        if not set(route["evidence"]) <= EVIDENCE:
            raise ValueError(f"Unknown evidence for {key}")
        for path in route["godot"]:
            if path not in files:
                raise ValueError(f"{key} missing reference {path}")
        for path in route["zig"]:
            if not (ROOT / path).exists():
                raise ValueError(f"{key} missing current path {path}")
        owners.update(route["tests"])
    unknown = owners.keys() - scripts
    missing = scripts - owners.keys()
    repeated = [test for test, count in owners.items() if count > 1]
    if missing or unknown or repeated:
        raise ValueError(f"Unassigned {sorted(missing)}, unknown {sorted(unknown)}, repeated {repeated}")
    shots = data["showcase"]
    if not shots or len({s["name"] for s in shots}) != len(shots):
        raise ValueError("Missing or repeated showcase views")
    for shot in shots:
        if len(shot["camera"]) != 6 or len(shot["at"]) != 2 or not 0 < shot["fov"] < 180:
            raise ValueError(f"Invalid camera for {shot['name']}")
    return ref, sorted(data["routes"], key=lambda r: r["priority"]), len(scripts), shots


def views(folder, shots):
    # camera is the reference rig after collision avoidance and terrain clamping.
    folder.mkdir(parents=True, exist_ok=False)
    legacy = [dict((k, v) for k, v in shot.items() if k != "camera") for shot in shots]
    godot = dict(out=str(folder.resolve() / "godot"), preset=2, settle=0.01, shots=legacy)
    zig = [dict(name=s["name"], camera=s["camera"], fov=s["fov"],
                light_time=s["time"], quality="high") for s in shots]
    for name, data in (("godot", godot), ("zig", zig)):
        (folder / f"{name}.json").write_text(json.dumps(data, indent=2) + "\n")
    print(f"Wrote {len(shots)} paired camera definitions to {folder}")


def start(folder, ref, routes):
    # Refuse to mix results from a prior build with this comparison.
    folder.mkdir(parents=True, exist_ok=False)
    revision = git("rev-parse", "HEAD")
    dirty = git("status", "--porcelain", "--untracked-files=no")
    for route in routes:
        here = folder / route["id"]
        here.mkdir()
        (here / "godot").mkdir()
        (here / "zig").mkdir()
        record = dict(route, godot_revision=ref, zig_revision=revision,
                      tracked_changes=dirty.splitlines(), platform="", device="", settings="",
                      fixture="", steps="", observer="", issue="", verdict="unverified",
                      observations={name: {"godot": "", "zig": "", "result": ""}
                                    for name in route["evidence"]})
        (here / "record.json").write_text(json.dumps(record, indent=2) + "\n")


def report(folder, ref, routes):
    # Surface stale and incomplete records even if their overall verdict looks good.
    current = git("rev-parse", "HEAD")
    incomplete = 0
    for route in routes:
        key = route["id"]
        path = folder / key / "record.json"
        status = "unverified"
        if path.is_file():
            record = json.loads(path.read_text())
            status = record["verdict"]
            if any(record.get(k) != v for k, v in route.items()) or record["godot_revision"] != ref:
                status = "changed procedure"
            elif record["zig_revision"] != current:
                status = "earlier build"
            elif status in ("matched", "intentional"):
                if record["tracked_changes"]:
                    status = "local edits"
                elif not all(record[k].strip() for k in ("observer", "platform", "device", "settings", "fixture", "steps")):
                    status = "missing setup"
                elif status == "intentional" and not record["issue"].strip():
                    status = "missing decision"
                elif not all(record["observations"][name][field].strip()
                             for name in route["evidence"] for field in ("godot", "zig", "result")):
                    status = "missing comparison"
            elif status not in ("unverified", "regressed", "blocked"):
                raise ValueError(f"Unknown verdict for {key}")
        print(f"P{route['priority']}  {key:20s}  {status}")
        incomplete += status not in ("matched", "intentional")
    print(f"{incomplete} of {len(routes)} routes need attention for this commit.")
    return int(incomplete > 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--route", action="append", help="Show a route in detail, repeat to select more")
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument("--report", type=Path, help="Summarize paired records against the current commit")
    actions.add_argument("--views", type=Path, help="Write matching Godot and Zig showcase view lists")
    actions.add_argument("--start", type=Path, help="Create an unused directory for evidence")
    args = parser.parse_args()
    ref, routes, count, shots = inventory()
    if args.views:
        if args.route:
            parser.error("--views writes the whole showcase")
        return views(args.views, shots)
    selected = set(args.route or [])
    missing = selected - {r["id"] for r in routes}
    if missing:
        parser.error(f"Unknown routes {sorted(missing)}")
    print(f"Godot 0.3.1 {ref[:10]}   current {git('rev-parse', '--short=10', 'HEAD')}")
    print(f"{count} reference test scripts assigned to {len(routes)} routes. No play checks run.")
    if selected:
        routes = [r for r in routes if r["id"] in selected]
    if args.report:
        if not args.report.is_dir():
            parser.error("Evidence folder does not exist")
        return report(args.report, ref, routes)
    for r in routes:
        print(f"P{r['priority']}  {r['id']:20s}  {', '.join(r['evidence'])}")
        if selected:
            print("   ", r["play"])
            print("   ", r["check"])
            print("    Reference", *r["godot"])
            print("    Tests", *(f"scripts/{t}_test.gd" for t in r["tests"]))
            print("    Current", *r["zig"])
    if args.start:
        start(args.start, ref, routes)
        print(f"Created {len(routes)} unverified records in {args.start}")


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.CalledProcessError) as err:
        sys.exit(f"Parity inventory failed. {err}")
