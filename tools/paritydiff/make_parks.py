#!/usr/bin/env python3
"""Generate and convert the 4 shared 0.3.1 start parks (showcase, starter, reserve, lab)."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from godot import run_godot

ROOT = Path(__file__).resolve().parents[2]
PARKS = ROOT / "tests/fixtures/paritydiff/parks"


def export_one(reference: Path, name: str, flags: list[str], helper: Path,
               ops: list[dict] | None = None, restart: bool = True,
               park_json: Path | None = None) -> None:
    PARKS.mkdir(parents=True, exist_ok=True)
    dest_json = PARKS / f"{name}.json"
    dest_save = PARKS / f"{name}.save"
    if dest_save.exists():
        dest_save.unlink()
    with tempfile.TemporaryDirectory(prefix=f"parity-park-{name}-") as temp:
        base = Path(temp)
        scen_path = base / "export.json"
        out_tsv = base / "out.tsv"
        scen = {
            "id": name,
            "restart_transients": restart,
            "export_park": str(dest_json.resolve()),
            "ops": ops or [],
            "seconds": 0,
            "metrics": [],
        }
        scen_path.write_text(json.dumps(scen), encoding="utf-8")
        rc, output = run_godot(
            reference, flags, scenario=scen_path, out_path=out_tsv,
            park_json=park_json, timeout=240.0,
        )
        if rc != 0 or "PARITYDIFF EXPORTED" not in output or "SCRIPT ERROR" in output:
            print(output, file=sys.stderr)
            raise SystemExit(f"failed to export {name} (rc={rc})")
        for line in output.splitlines():
            if line.startswith("PARITYDIFF"):
                print(line)
    # Convert JSON -> .save using offline importer.
    subprocess.run(
        [sys.executable, "-B", str(ROOT / "tools/import_park.py"),
         "--helper", str(helper.resolve()), str(dest_json), str(dest_save)],
        check=True,
    )


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("reference", type=Path, help="Path to imported 0ac406c5 checkout")
    p.add_argument("--helper", type=Path, default=ROOT / "zig-out/bin/import-park")
    p.add_argument("--only", help="Comma-separated subset: showcase,starter,reserve,lab")
    args = p.parse_args()
    ref = args.reference.resolve()
    only = set(args.only.split(",")) if args.only else {"showcase", "starter", "reserve", "lab"}

    if "showcase" in only:
        export_one(ref, "showcase", ["--showcase", "--deterministic", "--rng=12345", "--speed=1"], args.helper, restart=True)
    if "starter" in only:
        export_one(ref, "starter", ["--scratch", "--deterministic", "--rng=12345", "--speed=1"], args.helper, restart=True)
    if "reserve" in only:
        export_one(ref, "reserve", ["--reserve", "--stock", "--deterministic", "--rng=12345", "--speed=1"], args.helper, restart=False)
    if "lab" in only:
        export_one(ref, "lab", ["--demo", "--cells=128", "--deterministic", "--rng=12345", "--speed=1"],
                   args.helper, ops=[{"op": "setup_lab", "at": 0}], restart=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
