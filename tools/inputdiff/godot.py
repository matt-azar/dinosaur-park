#!/usr/bin/env python3
"""Record what Godot 0.3.1 does with every key in every player state.

Usage: tools/inputdiff/godot.py REFERENCE [--state PREFIX,...] [--again] [--out FILE]

REFERENCE is an imported checkout of shipping/godot at 0ac406c5 (run its
tools/setup.sh once). It is read only: the project is copied to a scratch
folder, record.gd is added as scripts/inputdiff_record.gd and main.gd starts
it on the second frame when --inputdiff is given. Each mode is its own run
(see RUNS). The lines are written, sorted by state, to
tests/fixtures/inputdiff/godot-0.3.1.tsv unless --out says otherwise.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[2]
REFERENCE_COMMIT = "0ac406c5bd0d88c787d1358f7cb7009fa8d166b1"
HOOK_AFTER = "\t_frame += 1\n"
HOOK = ('\tif _frame == 2 and _args.has("inputdiff"):\n'
        '\t\tadd_child(load("res://scripts/inputdiff_record.gd").new())\n')
# Each mode starts the game with its own flags. The prefix names its states.
RUNS = {
    "park": ["--demo", "--speed=1"],
    "reserve": ["--reserve", "--speed=1"],
    "survival": ["--reserve", "--camp", "--speed=1"],
    "mission_summit": ["--mission=summit", "--speed=1"],
    "mission_rex": ["--mission=rex", "--speed=1"],
}


def scratch(reference: Path, base: Path) -> Path:
    project = base / "project"
    project.mkdir()
    for entry in reference.iterdir():
        if entry.name in (".git", ".zig-cache"):
            continue
        target = project / entry.name
        if entry.name == "scripts":
            shutil.copytree(entry, target)
        elif entry.name == ".godot":
            shutil.copytree(entry, target, ignore=shutil.ignore_patterns("imported", "editor"))
            (target / "imported").symlink_to(entry / "imported", target_is_directory=True)
        elif entry.is_dir():
            target.symlink_to(entry, target_is_directory=True)
        else:
            shutil.copyfile(entry, target)
    main = project / "scripts/main.gd"
    text = main.read_text()
    at = text.index("func _process(delta: float) -> void:\n")
    hook = text.index(HOOK_AFTER, at) + len(HOOK_AFTER)
    main.write_text(text[:hook] + HOOK + text[hook:])
    shutil.copyfile(Path(__file__).with_name("record.gd"), project / "scripts/inputdiff_record.gd")
    return project


def record(reference: Path, flags: list[str], state: str, timeout: float) -> list[str]:
    with tempfile.TemporaryDirectory(prefix="inputdiff-", dir=os.environ.get("TMPDIR") or None) as temp:
        base = Path(temp)
        project = scratch(reference, base)
        env = os.environ.copy()
        for key in ("DATA", "CONFIG", "CACHE"):
            (base / key).mkdir()
            env[f"XDG_{key}_HOME"] = str(base / key)
        home = base / "home"
        home.mkdir()
        env["HOME"] = str(home)
        env["TMPDIR"] = str(base)
        command = ["godot", "--headless", "--fixed-fps", "60", "--path", str(project), "--",
                   *flags, f"--inputdiff={state or 'true'}", "--mute"]
        rows: list[str] = []
        lines: list[str] = []
        errors: list[str] = []
        with subprocess.Popen(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, bufsize=1) as game:
            timer = threading.Timer(timeout, game.kill)
            timer.start()
            try:
                for line in game.stdout:
                    line = line.rstrip("\n")
                    lines.append(line)
                    if line.startswith("INPUTDIFF\t"):
                        rows.append(line)
                        if line.split("\t")[2] == "SETUP":
                            print("  " + " ".join(line.split("\t")[1:4]), file=sys.stderr)
                    elif line.startswith("INPUTDIFF prepared") or line.startswith("INPUTDIFF-DEBUG"):
                        print(line, file=sys.stderr)
                    elif "SCRIPT ERROR" in line or line.startswith("ERROR:"):
                        errors.append(line)
                        # A broken recorder never finishes. Stop at once.
                        game.kill()
            finally:
                timer.cancel()
        if "INPUTDIFF DONE" not in lines or errors:
            sys.stderr.write("\n".join(lines[-60:]) + "\n")
            raise SystemExit(f"The 0.3.1 recording failed ({len(errors)} errors)")
        return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("reference", type=Path)
    parser.add_argument("--state", default="", help="only states starting with these (comma separated)")
    parser.add_argument("--mode", choices=sorted(RUNS), action="append", help="only these runs")
    parser.add_argument("--out", type=Path, default=ROOT / "tests/fixtures/inputdiff/godot-0.3.1.tsv")
    parser.add_argument("--timeout", type=float, default=3600)
    parser.add_argument("--again", action="store_true",
                        help="mark lines that differ from the last recording UNSTABLE (the test skips them)")
    parser.add_argument("--fresh", action="store_true", help="drop earlier UNSTABLE marks")
    parser.add_argument("--allow-archive", action="store_true",
                        help="allow an exported 0.3.1 archive directory without .git metadata")
    args = parser.parse_args()
    reference = args.reference.resolve()
    if not args.allow_archive:
        head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=reference, capture_output=True, text=True).stdout.strip()
        if head != REFERENCE_COMMIT:
            raise SystemExit(f"Expected 0.3.1 ({REFERENCE_COMMIT[:8]}) at {reference}, found {head[:8] or 'no checkout'}")
    if not (reference / ".godot/global_script_class_cache.cfg").is_file():
        raise SystemExit("Import the 0.3.1 project first (its tools/setup.sh)")
    rows: list[str] = []
    for mode in args.mode or sorted(RUNS):
        rows += record(reference, RUNS[mode], args.state, args.timeout)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    header = (f"# Godot 0.3.1 ({REFERENCE_COMMIT[:8]}) recorded by tools/inputdiff/godot.py. "
              "Columns: state, key, the fields the key changed (field=value, '-' for none), the message shown.\n")
    body = sorted(r.split("\t", 1)[1] for r in rows)
    earlier = [line for line in (args.out.read_text().splitlines() if args.out.is_file() else [])
               if line and not line.startswith("#")]
    # A line that changes between two recordings of the same build depends
    # on where guests and staff happen to be. It says nothing about a key.
    last = {tuple(line.split("\t")[:2]): line for line in earlier}
    for i, line in enumerate(body):
        state, key = line.split("\t")[:2]
        before = last.get((state, key))
        if before is None or before == line:
            continue
        if before.split("\t")[2] == "UNSTABLE" and not args.fresh:
            body[i] = before
        elif args.again:
            body[i] = f"{state}\t{key}\tUNSTABLE\t{' / '.join(f.split(chr(9), 2)[2] for f in (before, line)).replace(chr(9), ' ')}"
        else:
            print(f"changed since the last recording: {before!r} -> {line!r}", file=sys.stderr)
    if args.state:
        # Keep the other states' lines when recording a few again.
        prefixes = tuple(args.state.split(","))
        body = sorted([line for line in earlier if not line.startswith(prefixes)] + body)
    elif args.mode:
        recorded_states = {line.split("\t", 1)[0] for line in body}
        body = sorted([line for line in earlier if line.split("\t", 1)[0] not in recorded_states] + body)
    args.out.write_text(header + "\n".join(body) + "\n")
    print(f"{len(rows)} lines from 0.3.1 in {args.out}")


if __name__ == "__main__":
    main()
