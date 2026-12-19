#!/usr/bin/env python3
"""Run a paritydiff scenario or checksum invariance check on Godot 0.3.1 (read-only checkout)."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading

from reference_copy import isolated_env, make_scratch

ROOT = Path(__file__).resolve().parents[2]
RECORDER = Path(__file__).resolve().parent / "godot/recorder.gd"
HOOK_CODE = (
    '\tif _frame == 2 and _args.has("paritydiff"):\n'
    '\t\tadd_child(load("res://scripts/paritydiff_record.gd").new())\n'
)


def run_godot(reference: Path, flags: list[str], scenario: Path | None = None,
              out_path: Path | None = None, park_json: Path | None = None,
              passive: bool = False, timeout: float = 300.0) -> tuple[int, str]:
    with tempfile.TemporaryDirectory(prefix="paritydiff-031-") as temp:
        base = Path(temp)
        project = make_scratch(
            reference, base,
            hook_script=RECORDER if (scenario is not None or passive) else None,
            hook_code=HOOK_CODE if (scenario is not None or passive) else "",
        )
        extra = {}
        if passive:
            extra["PARITYDIFF_PASSIVE"] = "1"
        if scenario is not None:
            extra["PARITYDIFF_SCENARIO"] = str(scenario.resolve())
        if out_path is not None:
            out_path.parent.mkdir(parents=True, exist_ok=True)
            extra["PARITYDIFF_OUT"] = str(out_path.resolve())
        env = isolated_env(base, extra)
        if park_json is not None:
            save_dir = base / "DATA/godot/app_userdata/Dinosaur Park/saves"
            save_dir.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(park_json, save_dir / "parity.json")
        command = [
            "godot", "--headless", "--fixed-fps", "60", "--path", str(project), "--",
            *flags, "--mute",
        ]
        if scenario is not None or passive:
            command.append("--paritydiff")
        output_lines: list[str] = []
        with subprocess.Popen(
            command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, bufsize=1,
        ) as proc:
            timer = threading.Timer(timeout, proc.kill)
            timer.start()
            try:
                assert proc.stdout is not None
                for line in proc.stdout:
                    output_lines.append(line)
                    if "SCRIPT ERROR" in line or line.startswith("ERROR:"):
                        # Fail fast on script errors inside the recorder.
                        if "PARITYDIFF" in line or "paritydiff_record" in line:
                            proc.kill()
            finally:
                timer.cancel()
        return proc.returncode, "".join(output_lines)


def check_invariance(reference: Path, ticks: int = 300, seed: int = 12345) -> int:
    flags = ["--showcase", "--deterministic", f"--rng={seed}", f"--ticks={ticks}", "--rowsum"]
    rc_a, out_a = run_godot(reference, flags, passive=False, timeout=240.0)
    line_a = next((l.strip() for l in out_a.splitlines() if l.startswith("TICKS ")), "")
    rc_b, out_b = run_godot(reference, flags, passive=True, timeout=240.0)
    line_b = next((l.strip() for l in out_b.splitlines() if l.startswith("TICKS ")), "")
    if rc_a != 0 or not line_a:
        print(out_a, file=sys.stderr)
        print("baseline invariance run failed", file=sys.stderr)
        return 1
    if rc_b != 0 or not line_b:
        print(out_b, file=sys.stderr)
        print("recorder invariance run failed", file=sys.stderr)
        return 1
    print(f"baseline: {line_a}")
    print(f"recorder: {line_b}")
    if line_a != line_b:
        print("INVARIANCE MISMATCH", file=sys.stderr)
        return 1
    print("INVARIANCE OK")
    return 0


def run_scenario(reference: Path, scenario_path: Path, seed: int, out_path: Path,
                 timeout: float = 300.0) -> int:
    scen = json.loads(scenario_path.read_text(encoding="utf-8"))
    park_name = scen["park"]
    park_json = ROOT / "tests/fixtures/paritydiff/parks" / f"{park_name}.json"
    if not park_json.is_file():
        print(f"missing start park: {park_json}", file=sys.stderr)
        return 1
    flags = ["--load=parity", "--deterministic", f"--rng={seed}", "--speed=4"]
    rc, output = run_godot(reference, flags, scenario=scenario_path, out_path=out_path,
                           park_json=park_json, timeout=timeout)
    if rc != 0 or "PARITYDIFF DONE" not in output or "SCRIPT ERROR" in output:
        if out_path.exists():
            out_path.unlink()
        print(output, file=sys.stderr)
        print(f"0.3.1 scenario {scen.get('id')} seed={seed} failed (rc={rc})", file=sys.stderr)
        return 1
    print(f"0.3.1 recorded {scen.get('id')} seed={seed} -> {out_path}")
    return 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("reference", type=Path, help="Path to imported 0ac406c5 checkout")
    p.add_argument("--check-invariance", action="store_true")
    p.add_argument("--ticks", type=int, default=300)
    p.add_argument("--scenario", type=Path)
    p.add_argument("--seed", type=int, default=101)
    p.add_argument("--out", type=Path)
    p.add_argument("--timeout", type=float, default=300.0)
    args = p.parse_args()
    ref = args.reference.resolve()
    if args.check_invariance:
        return check_invariance(ref, args.ticks, args.seed)
    if not args.scenario or not args.out:
        p.error("--scenario and --out required unless --check-invariance is set")
    return run_scenario(ref, args.scenario.resolve(), args.seed, args.out.resolve(), args.timeout)


if __name__ == "__main__":
    raise SystemExit(main())
