#!/usr/bin/env python3
"""Run extra measurements against an isolated, imported 0.3.1 checkout.

The supplied directory is read-only. The chosen measurement entry point is
replaced only in a temporary project. Normal Godot and Zig runners remain independent gates.
"""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
REF = json.loads((ROOT / "tests/fixtures/parity.json").read_text())["reference"]


def run(reference, probe, method, args, marker, timeout, title=False):
    main = Path("scripts/ui/title.gd" if title else "scripts/main.gd")
    source = subprocess.check_output(["git", "show", f"{REF}:{main}"], cwd=ROOT)
    if (reference / main).read_bytes() != source:
        raise SystemExit(f"Expected the original {main} at {REF}")
    if not (reference / ".godot/global_script_class_cache.cfg").is_file():
        raise SystemExit("Import the archived Godot project and build its native library first")
    script = source.decode()
    start = script.index("\n", script.index(f"func {method}() -> void:"))
    end = script.find("\nfunc ", start + 1)
    if end < 0:
        end = len(script)
    code = probe.read_text()
    with tempfile.TemporaryDirectory(prefix="reference-play-") as temp:
        base = Path(temp)
        project = base / "project"
        # Copy only the files that can change during the run. Point imported
        # assets and the compiled extension at the reference project.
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
        (project / main).write_text(script[:start] + "\n" + code + "\n" + script[end:])
        env = os.environ.copy()
        for key in ("DATA", "CONFIG", "CACHE"):
            (base / key).mkdir()
            env[f"XDG_{key}_HOME"] = str(base / key)
        try:
            run = subprocess.run(
                ["godot", "--headless", "--fixed-fps", "60", "--path", str(project), "--", *args],
                env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                text=True, timeout=timeout)
        except subprocess.TimeoutExpired as exc:
            # A failed assertion can leave the headless scene running.
            # Print the first script errors before its temporary copy goes away.
            print((exc.stdout or b"")[:8192].decode(errors="replace"))
            raise SystemExit(f"Reference measurement exceeded {timeout:g} seconds") from exc
        print(run.stdout, end="")
        if (run.returncode or marker not in run.stdout or
                re.search(r"ERROR:|FAIL|SCRIPT ERROR|leaked at exit|still in use at exit", run.stdout)):
            raise SystemExit("Reference measurement failed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path)
    parser.add_argument("--probe", type=Path, default=Path(__file__).with_name("brush.gd"))
    parser.add_argument("--title", action="store_true", help="Probe the title menu instead of a running park")
    parser.add_argument("--method", default="_brush_test")
    parser.add_argument("--marker", default="BRUSH PROBE PASS")
    parser.add_argument("--timeout", type=float, default=120)
    args, flags = parser.parse_known_args()
    if flags and flags[0] != "--":
        parser.error("separate game flags with --")
    run(args.reference.resolve(), args.probe, args.method,
        flags[1:] or ["--brushtest", "--cells=128"], args.marker, args.timeout, args.title)


if __name__ == "__main__":
    main()
