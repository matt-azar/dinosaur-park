#!/usr/bin/env python3
"""Build from a new, source-only directory. Never publish a game."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import sys
import tarfile
import zipfile

from build_version import GAME, source_label

ROOT = Path(__file__).resolve().parents[2]
ZIG = "0.17.1"
GENERATED = (
    "data/game.json", "data/rules.zig", "data/roof_heights.zig",
    "data/targets.dpt", "data/camp.dpz", "data/outpost.dpz",
    "data/rooms.dpz", "data/wildlife.dpz",
    "src/viewer/atlas.rgba", "src/viewer/atlas.kern", "src/viewer/atlas.zig",
    "src/viewer/office.rgba",
)
ASSETS = {
    "dave": {"bin", "md"}, "fonts": {"ttf", "txt"}, "icons/build": {"png"},
    "licenses": {"txt"}, "models": {"glb", "hits", "md", "png"},
    "people": {"md", "png"}, "portraits": {"png"}, "sounds": {"ogg"},
    "speech": {"ogg", "json"}, "staff": {"json"},
    "standalone": {"glb", "png", "svg", "md", "json"},
}
CODE = ("src", "data", "tests", "tools/standalone", "tools/desktop")
# The second index lists are offline art inputs. Rebuilding them from GLBs
# requires meshoptimizer, which is optional for ordinary source builds.
EXTRA = ("view", "build.zig", "build.zig.zon", "assets/boot.png",
         "data/scenery.dpz", "tools/environment/simplify.py",
         "src/ui/clay/layout.c", "src/ui/clay/LICENSE",
         "tools/sound/park_vorbis.c", "tools/sound/prepare.py",
         "tools/standalone.sh", "tools/models.sh", "tools/run.sh", "tools/view.sh", "tools/import_park.py",
         "tools/standalone-starts.sh", "tools/web.sh", "tools/desktop.sh")
PREFIXES = (*CODE, *EXTRA, *(f"assets/{name}" for name in ASSETS))
SOURCE_EXT = frozenset("""zig sh py h html mjs md vert frag glsl svg json jsonl csv tsv save txt land""".split())
CHANNELS = ("linux", "windows", "macos", "web")


def source_file(name):
    path = PurePosixPath(name)
    if path.is_absolute() or ".." in path.parts or "\\" in name:
        raise ValueError(f"Unexpected source path {name}")
    if name in GENERATED or name == "data/scenarios/bake_summit.py":
        return False
    if name in EXTRA:
        return True
    suffix = path.suffix[1:]
    if name.startswith("assets/"):
        return any(name.startswith(f"assets/{key}/") and suffix in exts for key, exts in ASSETS.items())
    return suffix in SOURCE_EXT and any(name.startswith(folder + "/") for folder in CODE)


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def export_source(src):
    """Select committed inputs without depending on the index or untracked files."""
    commit, timestamp = subprocess.check_output(
        ["git", "log", "-1", "--format=%H %ct", "HEAD"], cwd=ROOT, text=True).split()
    print(f"Exporting committed sources at {commit}", flush=True)
    src.mkdir()
    files = {}
    # Stream only declared subtrees. Do not request the personal parks directory.
    with subprocess.Popen(["git", "archive", "--format=tar", commit, "--", *PREFIXES],
                          cwd=ROOT, stdout=subprocess.PIPE) as proc:
        try:
            with tarfile.open(fileobj=proc.stdout, mode="r|") as archive:
                for item in archive:
                    if item.isdir() or not source_file(item.name):
                        continue
                    if not item.isfile():
                        raise ValueError(f"Expected a regular source file at {item.name}")
                    path = src / item.name
                    path.parent.mkdir(parents=True, exist_ok=True)
                    with archive.extractfile(item) as f, path.open("xb") as out:
                        shutil.copyfileobj(f, out)
                    path.chmod(0o755 if item.mode & 0o111 else 0o644)
                    files[item.name] = digest(path)
        finally:
            proc.stdout.close()
        if proc.wait():
            raise ValueError("git archive could not read the declared sources")
    if "src/kernels/standalone.zig" not in files:
        raise ValueError("Missing park module root")
    report = {"commit": commit, "timestamp": int(timestamp), "version": source_label(src, commit, timestamp), "zig": ZIG, "files": files}
    write_json(src / "SOURCE.json", report)
    print(f"Exported {len(files):,} source files. Generated packs are rebuilt from source.")
    return report


def matches_version(record, expected):
    # Early beta exports used the old name. Still require the exact version and commit.
    actual = record.get("version", expected)
    return actual == expected or actual == expected.replace(GAME + " v", "DP-Zig v", 1)


def verify_source(src, generated=()):
    report = json.loads((src / "SOURCE.json").read_bytes())
    expected = source_label(src, report["commit"], report["timestamp"])
    if not matches_version(report, expected):
        raise ValueError("Source version does not match the committed revision")
    if report["zig"] != ZIG:
        raise ValueError(f"Source export requires Zig {report['zig']}")
    actual = {p.relative_to(src).as_posix() for p in src.rglob("*") if p.is_file()}
    actual.difference_update(("SOURCE.json", *generated))
    if actual != report["files"].keys():
        changed = sorted(actual ^ report["files"].keys())
        raise ValueError(f"Use a fresh source export. Unexpected or missing entries: {changed[:5]}")
    for name, sha in report["files"].items():
        path = src / name
        if not source_file(name) or path.is_symlink() or sha != digest(path):
            raise ValueError(f"Modified or disallowed input {name}")
    return report


def verify_build(out):
    """Recheck a completed local build without running any of its programs."""
    info = json.loads((out / "build.json").read_bytes())
    src = out / "source"
    if digest(src / "SOURCE.json") != info["manifest"]:
        raise ValueError("The source manifest has changed")
    generated = info["generated"]
    if set(generated) not in (set(GENERATED), set(GENERATED[:8])) or (
            info["target"] != "headless" and set(generated) != set(GENERATED)):
        raise ValueError("Incomplete generated source set")
    report = verify_source(src, generated)
    expected = source_label(src, report["commit"], report["timestamp"])
    if not matches_version(info, expected):
        raise ValueError("Build version does not match the source")
    if (report["commit"] != info["commit"] or report["zig"] != info["zig"]
            or len(report["files"]) != info["inputs"]):
        raise ValueError("Build and source identities differ")
    for name, sha in generated.items():
        if (src / name).is_symlink() or digest(src / name) != sha:
            raise ValueError(f"Changed generated file {name}")
    expected = {"build/bin/park", "starter.save", "showcase.save", "opening/park.save",
                "resume.save", "notices/credits.txt", "notices/LICENSES.txt"}
    target = info["target"]
    if target != "headless":
        expected.add("models.dp")
    if target in ("viewer", "all"):
        expected.add("build/bin/park-view")
    desktop = set()
    codec = info.get("desktop_audio", "pcm")
    if codec not in ("pcm", "vorbis"):
        raise ValueError("Unknown desktop recording format")
    for channel in CHANNELS:
        if target in (channel, "all"):
            archive = f"packages/{channel}/DinosaurPark-{channel}.zip"
            expected.update((archive, archive + ".sha256"))
            if channel != "web":
                desktop.add(archive)
    if info["artifacts"].keys() != expected:
        raise ValueError("Missing or unexpected build outputs")
    for name, record in info["artifacts"].items():
        path = out / name
        if (path.is_symlink() or path.stat().st_size != record["size"]
                or digest(path) != record["sha256"]):
            raise ValueError(f"Changed build output {name}")
        if name in desktop:
            with zipfile.ZipFile(path) as package:
                compact = b"\nAudio Ogg Vorbis (" in package.read("BUILD.txt")
                if compact != (codec == "vorbis"):
                    raise ValueError(f"Unexpected audio selection in {name}")
    print(f"Verified {info['inputs']:,} inputs, {len(generated)} generated files and "
          f"{len(expected)} outputs from {info['commit']}")


def build(args, src, report):
    out = args.output
    # All intermediate files, installed tools, profiles, saves and caches for
    # this invocation are outside the caller's checkout and profile.
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("PARK_", "ZIG_", "UV_PROJECT"))}
    env.update({
        "PARK_BUILD_DIR": str(out / "build"), "PARK_PROFILE": str(out / "profile"),
        "PARK_STAFF": str(src / "assets/staff"), "PARK_ADVICE": str(src / "assets/dave"),
        "PARK_AUDIO": str(src / "assets"), "PARK_CREDITS": str(out / "notices/credits.txt"),
        "ZIG_GLOBAL_CACHE_DIR": str(out / "cache/zig"), "ZIG_LOCAL_CACHE_DIR": str(out / "build/cache"),
        "XDG_CACHE_HOME": str(out / "cache"), "XDG_CONFIG_HOME": str(out / "config"),
        "XDG_DATA_HOME": str(out / "data"), "PYTHONNOUSERSITE": "1", "PYTHONDONTWRITEBYTECODE": "1",
        "SOURCE_DATE_EPOCH": str(report["timestamp"]), "UV_CACHE_DIR": str(out / "cache/uv"),
        "TMPDIR": str(out / "tmp"),
    })
    (out / "tmp").mkdir()
    exe = out / "build/bin/park"
    catalog = src / "data"
    jobs = f"-j{args.jobs}"

    def run(*cmd, cwd=src, capture=False, target=None):
        print("+", *cmd, flush=True)
        return subprocess.run(cmd, cwd=cwd, env=env, check=True, text=True,
                              stdout=subprocess.PIPE if capture else target).stdout

    version = run("zig", "version", capture=True).strip()
    if version != ZIG:
        raise ValueError(f"Expected Zig {ZIG}, got {version}")
    run(sys.executable, "-B", catalog / "export.py")
    run(sys.executable, "-B", catalog / "models.py", "rebuild")
    run(sys.executable, "-B", "tools/standalone/notices.py", out / "notices")
    if args.target != "headless" or args.tests:
        run("uv", "run", "--script", "tools/standalone/art/hud.py")
    flags = [jobs, "-Doptimize=ReleaseSafe", "--prefix", out / "build", "--cache-dir",
             out / "build/cache", "--summary", "all"]
    run("zig", "build", "install", *flags, cwd=src)
    env["PARK_EXE"] = str(exe)
    if args.tests:
        run("zig", "build", "test", *flags, cwd=src)
    # The normal opening checks research, ticket revenue and deterministic
    # resumption from in-flight work at different worker counts.
    with (out / "opening.log").open("x") as log:
        run("tests/park.sh", out / "opening", target=log)
    saves = []
    for recipe in ("starter", "showcase"):
        save = out / f"{recipe}.save"
        run(exe, recipe, "--save", save)
        run(exe, "verify", save)
        saves.append(save)
    run(exe, "run", saves[1], "90", "--threads", "4", "--save", out / "resume.save")
    run(exe, "verify", out / "resume.save")
    outputs = [exe, *saves, out / "opening/park.save", out / "resume.save",
               out / "notices/credits.txt", out / "notices/LICENSES.txt"]
    models = out / "models.dp"
    if args.target != "headless":
        run("tools/models.sh", models)
        outputs.append(models)
    if args.target in ("viewer", "all"):
        sdk = Path(run("src/viewer/setup.sh", *(["--software"] if args.software else []),
                       capture=True).strip())
        run("zig", "build", "viewer", f"-Dviewer-sdk={sdk}", *flags, cwd=src)
        view = exe.with_name("park-view")
        outputs.append(view)
        if args.software or args.play:
            for path in (out / "opening/park.save", saves[1]):
                cmd = [view, "--check", path, "--models", models, "--threads", str(args.jobs)]
                if args.software:
                    cmd = ["bash", "-ec", 'source "$1"; shift; exec "$@"', "software", sdk / "software.sh", *cmd]
                run(*cmd, cwd=out)
    targets = CHANNELS if args.target == "all" else ([args.target] if args.target in CHANNELS else [])
    for platform in targets:
        web = platform == "web"
        channel = out / "packages" / platform
        driver = "tools/web.sh" if web else "tools/desktop.sh"
        run(driver, "build" if web else platform, "--models", models, "--notices", out / "notices",
            "--starter", saves[0], "--showcase", saves[1], "--jobs", str(args.jobs), "--output", channel,
            *(["--compact-audio"] if args.compact_audio and not web else []))
        archive = channel / f"DinosaurPark-{platform}.zip"
        # A cross-build can check structure and hashes here. Native play
        # belongs on the matching system. Wine is a separate opt-in trial.
        launch = args.play and (web or platform == "linux" and sys.platform == "linux"
                               or platform == "macos" and sys.platform == "darwin")
        run(driver, "check", archive, *(["--play"] if launch else []))
        outputs.extend([archive, archive.with_suffix(".zip.sha256")])
    generated = {s: digest(src / s) for s in GENERATED if (src / s).is_file()}
    if len(generated) != (len(GENERATED) if args.target != "headless" or args.tests else 8):
        raise ValueError("Incomplete generated source set")
    write_json(out / "build.json", {
        "version": source_label(src, report["commit"], report["timestamp"]),
        "commit": report["commit"], "zig": version, "target": args.target, "inputs": len(report["files"]),
        "manifest": digest(src / "SOURCE.json"), "generated": generated,
        **({"desktop_audio": "vorbis" if args.compact_audio else "pcm"}
           if args.target in ("all", "linux", "windows", "macos") else {}),
        "artifacts": {str(p.relative_to(out)): {"size": p.stat().st_size, "sha256": digest(p)}
                      for p in outputs},
    })
    print(f"Completed {args.target} from {source_label(src, report['commit'], report['timestamp'])}. See {out / 'build.json'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("source", "headless", "viewer", *CHANNELS, "all", "verify"))
    parser.add_argument("output", type=Path, help="New directory outside the checkout, or an existing build for verify")
    parser.add_argument("--jobs", type=int, choices=(1, 2), default=2)
    parser.add_argument("--software", action="store_true", help="Use the private CPU Vulkan SDK for viewer checks")
    parser.add_argument("--tests", action="store_true", help="Also build and run the native unit suites")
    parser.add_argument("--play", action="store_true", help="Also launch local viewer and matching packages")
    parser.add_argument("--compact-audio", action="store_true",
                        help="Opt into the original Ogg recordings in desktop packages")
    args = parser.parse_args()
    if args.compact_audio and args.target not in ("all", "linux", "windows", "macos"):
        parser.error("--compact-audio requires at least one desktop package")
    if args.target == "verify":
        if args.tests or args.software or args.play:
            parser.error("Verification only reads a completed build")
        return verify_build(args.output.resolve())
    if args.software and args.target not in ("viewer", "all"):
        parser.error("--software is for viewer checks")
    if args.target == "source" and (args.tests or args.play) or args.target == "headless" and args.play:
        parser.error("Choose a target that provides those checks")
    args.output = args.output.resolve()
    if args.output.is_relative_to(ROOT):
        parser.error("Choose a directory outside the source tree")
    # Running the script again from a source export requires no Git, network
    # checkout or parent project. Generated files exist only in the new copy.
    if (ROOT / "SOURCE.json").is_file():
        report = verify_source(ROOT)
        src = args.output if args.target == "source" else args.output / "source"
        if args.output.exists():
            raise FileExistsError(args.output)
        shutil.copytree(ROOT, src)
    elif args.target == "source":
        args.output.parent.mkdir(parents=True, exist_ok=True)
        return export_source(args.output)
    else:
        args.output.mkdir(parents=True)
        src = args.output / "source"
        report = export_source(src)
        verify_source(src)
    if args.target != "source":
        build(args, src, report)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError, subprocess.CalledProcessError, tarfile.TarError, zipfile.BadZipFile) as error:
        sys.exit(f"Standalone build stopped: {error}")
