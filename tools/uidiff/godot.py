#!/usr/bin/env python3
"""Record every visible interface element of Godot 0.3.1, view by view.

Usage: tools/uidiff/godot.py REFERENCE [--view PREFIX,...] [--shots DIR] [--out FILE]

REFERENCE is an imported checkout of shipping/godot at 0ac406c5 (run its
tools/setup.sh once), the same one the key comparison uses. It is read only:
the key comparison's scratch copy is made (tools/inputdiff/godot.py), this
folder's record.gd is added as scripts/uidiff_record.gd and main.gd starts it
on the second frame when --uidiff is given. Lines go to
tests/fixtures/uidiff/godot-0.3.1.jsonl unless --out says otherwise.

The game runs in a virtual X display (xvfb-run) with the OpenGL renderer and
the 3D world switched off. With --shots it also saves a picture of the
interface alone over flat gray for each view, for tools/uidiff/sheet.py.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/inputdiff"))
import godot as keys  # noqa: E402  the key comparison's runner

HOOK = ('\tif _frame == 2 and _args.has("uidiff"):\n'
        '\t\tadd_child(load("res://scripts/uidiff_record.gd").new())\n')
SIZE = (1600, 900)


def scratch(reference: Path, base: Path) -> Path:
    project = keys.scratch(reference, base)
    main = project / "scripts/main.gd"
    text = main.read_text()
    at = text.index(keys.HOOK)
    main.write_text(text[:at] + HOOK + text[at:])
    shutil.copyfile(Path(__file__).with_name("record.gd"), project / "scripts/uidiff_record.gd")
    return project


def record(reference: Path, flags: list[str], views: str, shots: Path | None, timeout: float) -> list[dict]:
    with tempfile.TemporaryDirectory(prefix="uidiff-") as temp:
        base = Path(temp)
        project = scratch(reference, base)
        env = os.environ.copy()
        for key in ("DATA", "CONFIG", "CACHE"):
            (base / key).mkdir()
            env[f"XDG_{key}_HOME"] = str(base / key)
        args = [*flags, f"--uidiff={views or 'true'}", "--mute"]
        if shots:
            shots.mkdir(parents=True, exist_ok=True)
            args.append(f"--uidiff-shots={shots.resolve()}")
        # Headless Godot lays out a 64 x 64 window, so the layout needs a
        # (virtual) display. The world is not drawn (record.gd), so it is quick.
        env.pop("WAYLAND_DISPLAY", None)
        command = ["xvfb-run", "-a", "-s", f"-screen 0 {SIZE[0]}x{SIZE[1]}x24", "godot", "--path", str(project),
                   "--display-driver", "x11", "--rendering-driver", "opengl3",
                   "--resolution", f"{SIZE[0]}x{SIZE[1]}", "--fixed-fps", "60", "--", *args]
        rows: list[dict] = []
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
                    if line.startswith("UIDIFF\t"):
                        row = json.loads(line.split("\t", 1)[1])
                        rows.append(row)
                        if row.get("kind") == "FAILED":
                            print(f"  {row['view']}: FAILED", file=sys.stderr)
                    elif line.startswith("UIDIFF-INFO"):
                        print(line, file=sys.stderr)
                    elif "SCRIPT ERROR" in line:
                        errors.append(line)
                        game.kill()
            finally:
                timer.cancel()
        if "UIDIFF DONE" not in lines or errors:
            sys.stderr.write("\n".join(lines[-60:]) + "\n")
            raise SystemExit(f"The 0.3.1 recording failed ({len(errors)} errors)")
        return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("reference", type=Path)
    parser.add_argument("--view", default="", help="only views starting with these (comma separated)")
    parser.add_argument("--shots", type=Path, help="save a picture of each view's interface here")
    parser.add_argument("--out", type=Path, default=ROOT / "tests/fixtures/uidiff/godot-0.3.1.jsonl")
    parser.add_argument("--timeout", type=float, default=3600)
    args = parser.parse_args()
    reference = args.reference.resolve()
    head = subprocess.run(["git", "rev-parse", "HEAD"], cwd=reference, capture_output=True, text=True).stdout.strip()
    if head != keys.REFERENCE_COMMIT:
        raise SystemExit(f"Expected 0.3.1 ({keys.REFERENCE_COMMIT[:8]}) at {reference}, found {head[:8] or 'no checkout'}")
    if not (reference / ".godot/global_script_class_cache.cfg").is_file():
        raise SystemExit("Import the 0.3.1 project first (its tools/setup.sh)")
    rows = record(reference, ["--showcase", "--speed=0"], args.view, args.shots, args.timeout)
    views = sorted({r["view"] for r in rows})
    earlier: list[str] = []
    if args.view and args.out.is_file():
        # Keep the other views' lines when recording a few again.
        earlier = [line for line in args.out.read_text().splitlines()
                   if line and not line.startswith("#") and json.loads(line)["view"] not in views]
    body = earlier + [json.dumps(r, sort_keys=True) for r in rows]
    body.sort(key=lambda line: (json.loads(line)["view"], json.loads(line).get("z", 0)))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    header = (f"# Godot 0.3.1 ({keys.REFERENCE_COMMIT[:8]}) recorded by tools/uidiff/godot.py at "
              f"{SIZE[0]}x{SIZE[1]}, interface scale 100%. One element per line, window pixels.\n")
    args.out.write_text(header + "\n".join(body) + "\n")
    print(f"{len(rows)} elements in {len(views)} views from 0.3.1 in {args.out}")


if __name__ == "__main__":
    main()
