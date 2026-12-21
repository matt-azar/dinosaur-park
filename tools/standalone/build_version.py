"""Identify committed builds independently of the compiler and save formats."""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[2]
GAME = "Dinosaur Park"


# Pin the release snapshots so future branch updates cannot relabel them.
GODOT_RELEASES = {
    "4ab3e652af237a9680d58ef91f4418654146b49c": "0.3.0",  # master, Devlog 3
    "0ac406c5bd0d88c787d1358f7cb7009fa8d166b1": "0.3.1",  # shipping/godot
}


def package_version(manifest):
    match = re.search(r'^\s*\.version\s*=\s*"([^"]+)"', manifest, re.MULTILINE)
    if not match or not re.fullmatch(r"\d+\.\d+\.\d+(-(dev|beta\.\d+))?", match[1]):
        raise ValueError("Invalid game version in build.zig.zon")
    return match[1]


def label(commit, timestamp, edition=GAME, manifest=None):
    package = package_version(manifest) if edition == GAME and manifest else None
    if edition == "DP-Godot" and commit in GODOT_RELEASES:
        version = GODOT_RELEASES[commit]
    elif package and package != "0.0.0":
        version = package
    else:
        # Preserve old build reports and the independent Geonomos numbering.
        date = datetime.fromtimestamp(int(timestamp), timezone.utc)
        version = f"{date:%Y.%m.%d}"
        if edition == GAME:
            edition = "DP-Zig"  # Match pre-versioning reports.
    return f"{edition} v{version}+g{commit[:8]}"


def source_label(src, commit, timestamp):
    path = src / "build.zig.zon"
    return label(commit, timestamp, manifest=path.read_text() if path.is_file() else None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision", nargs="?")
    parser.add_argument("--edition", choices=(GAME, "DP-Godot", "Geonomos"),
                        type=lambda value: GAME if value == "DP-Zig" else value)
    parser.add_argument("--repo", type=Path, default=ROOT)
    args = parser.parse_args()
    manifest = args.repo / "SOURCE.json"
    if manifest.is_file():
        if args.revision or args.edition not in (None, GAME):
            parser.error("A standalone export contains only its recorded Dinosaur Park revision")
        source = json.loads(manifest.read_bytes())
        print(source_label(args.repo, source["commit"], source["timestamp"]))
        return
    else:
        if args.edition == "Geonomos" and args.repo == ROOT:
            parser.error("Specify the Geonomos checkout with --repo")
        ref = args.revision or ("shipping/godot" if args.edition == "DP-Godot" else "HEAD")
        if ref in ("master", "shipping/godot"):
            local = subprocess.run(["git", "show-ref", "--quiet", "--verify", "refs/heads/" + ref], cwd=args.repo)
            if local.returncode:
                ref = "origin/" + ref
        commit, stamp = subprocess.check_output(
            ["git", "show", "-s", "--format=%H %ct", "--end-of-options", ref + "^{commit}"],
            cwd=args.repo, text=True).split()
    edition = args.edition or ("DP-Godot" if commit in GODOT_RELEASES else GAME)
    package = None
    if edition == GAME:
        package = subprocess.run(["git", "show", f"{commit}:build.zig.zon"], cwd=args.repo,
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout
    print(label(commit, stamp, edition, package))


if __name__ == "__main__":
    main()
