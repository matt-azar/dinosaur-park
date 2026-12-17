"""Identify committed builds independently of the compiler and save formats."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]


def label(commit, timestamp, edition="DP-Zig"):
    date = datetime.fromtimestamp(int(timestamp), timezone.utc)
    return f"{edition} v{date:%Y.%m.%d}+g{commit[:8]}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision", nargs="?")
    parser.add_argument("--edition", choices=("DP-Zig", "DP-Godot", "Geonomos"), default="DP-Zig")
    parser.add_argument("--repo", type=Path, default=ROOT)
    args = parser.parse_args()
    manifest = args.repo / "SOURCE.json"
    if manifest.is_file():
        if args.revision or args.edition != "DP-Zig":
            parser.error("A standalone export contains only its recorded DP-Zig revision")
        source = json.loads(manifest.read_bytes())
        commit, stamp = source["commit"], source["timestamp"]
    else:
        if args.edition == "Geonomos" and args.repo == ROOT:
            parser.error("Specify the Geonomos checkout with --repo")
        ref = args.revision or ("shipping/godot" if args.edition == "DP-Godot" else "HEAD")
        commit, stamp = subprocess.check_output(
            ["git", "show", "-s", "--format=%H %ct", "--end-of-options", ref + "^{commit}"],
            cwd=args.repo, text=True).split()
    print(label(commit, stamp, args.edition))


if __name__ == "__main__":
    main()
