"""Build an installable standalone desktop archive. There is no upload path."""
import argparse
from datetime import datetime, timezone
from functools import partial
import os
import platform
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

import check
import macos
import sdk
import vorbis
import windows

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "tools"
VIEWER = ROOT / "src/viewer"
sys.path.insert(0, str(TOOLS / "standalone"))
from build_version import package_version


def compile_game(target, include, work, binary, jobs, *libraries, audio=()):
    """Translate the target's own headers. The viewer embeds shaders and fonts."""
    work.mkdir()
    bindings = subprocess.check_output(
        ["zig", "translate-c", "-lc", "-target", target, "-I", include, VIEWER / "sdl.h"])
    shader_args = ["--metal"] if "-macos" in target else []
    shaders = subprocess.check_output(
        [sys.executable, VIEWER / "shaders/build.py", work, *shader_args])
    flags = b"pub const park_package = true;\n"
    if audio:
        flags += b"pub const park_compact_audio = true;\n"
    (work / "sdl.zig").write_bytes(bindings + b"\n" + shaders + flags)
    # x86-64 builds need x86_64_v2 (SSE4.2, POPCNT; Matt, 2026-12-20), as the Godot library.
    cpu = ["-mcpu", "x86_64_v2"] if target.startswith("x86_64-") else []
    sdk.run("zig", "build-exe", f"-j{jobs}", "-target", target, *cpu, "-O", "ReleaseFast",
            "-fllvm", "-fstrip", "-fno-each-lib-rpath", "--stack", "16777216",
            *audio, "src/ui/clay/layout.c", "--dep", "park", "--dep", "content", "--dep", "sdl", "-Mroot=src/view.zig",
            "-Mcontent=data/root.zig", "-Mpark=src/kernels/standalone.zig", f"-Msdl={work / 'sdl.zig'}",
            "-lc", *libraries, f"-femit-bin={binary}", cwd=ROOT)


def linux(args, work, install, compile_game):
    prefix = sdk.linux_sdl(args.jobs)
    binary = install / "DinosaurPark.x86_64"
    compile_game(sdk.LINUX, prefix / "include", work / "linux", binary,
                 args.jobs, "-L", prefix / "lib", "-lSDL3", "-rpath", "$ORIGIN")
    sdk.check_elf(binary, game=True)
    shutil.copyfile(prefix / "lib/libSDL3.so.0", install / "libSDL3.so.0")
    shutil.copyfile(ROOT / "tools/desktop/pick_gpu.sh", install / "pick_gpu.sh")
    shutil.copy(TOOLS / "desktop/DinosaurPark.sh", install)
    (install / ".itch.toml").write_text(
        '[[actions]]\nname = "play"\npath = "DinosaurPark.sh"\n', encoding="utf-8")


def content(args, base):
    """Assemble only the resources the packaged viewer can open."""
    sdk.run(sys.executable, ROOT / "tools/standalone/notices.py", args.notices, "--check")
    for path in sorted(args.notices.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"Unexpected symlink in {args.notices}")
        if path.is_file():
            target = base / path.relative_to(args.notices)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, target)
    sdk.notices(base / "LICENSES.txt")
    for src, name in ((args.starter, "starter.save"), (args.showcase, "showcase.save")):
        check.save(src)
        shutil.copyfile(src, base / name)
    shutil.copyfile(args.models, base / "models.dp")
    # This checks the actual directory, rig, texture and building references in
    # the candidate, including content a particular showcase never displays.
    backend = "-fno-llvm" if platform.machine() == "x86_64" else "-fllvm"
    sdk.run("zig", "test", f"-j{args.jobs}", "-O", "ReleaseSafe", backend,
            "--dep", "park", "--dep", "content", "-Mroot=src/model_test.zig",
            "-Mcontent=data/root.zig", "-Mpark=src/kernels/standalone.zig", "--test-filter", "every exported material",
            cwd=ROOT, env=dict(os.environ, PARK_TEST_MODELS=str(base / "models.dp")))
    for folder, suffix in (("dave", "bin"), ("staff", "json")):
        dest = base / "assets" / folder
        dest.mkdir(parents=True)
        for path in (ROOT / "assets" / folder).glob(f"*.{suffix}"):
            shutil.copyfile(path, dest / path.name)
    audio = ["--compact-audio"] if args.compact_audio else []
    sdk.run(sys.executable, TOOLS / "sound/prepare.py", ROOT / "assets", base / "assets", *audio)


def archive(install, target):
    # Fixed timestamps, lexical order and normalized modes keep archive metadata
    # independent of checkout times and umask. Keep the launcher executable.
    with zipfile.ZipFile(target, "x", zipfile.ZIP_DEFLATED, compresslevel=1) as out:
        for path in sorted(install.rglob("*")):
            member = zipfile.ZipInfo(path.relative_to(install).as_posix())
            member.create_system = 3
            if path.is_symlink():
                member.external_attr = 0o120777 << 16
                out.writestr(member, os.readlink(path))
                continue
            if path.is_dir():
                continue
            member.external_attr = (0o100755 if path.stat().st_mode & 0o111 else 0o100644) << 16
            member.compress_type = zipfile.ZIP_DEFLATED
            with path.open("rb") as src, out.open(member, "w") as dst:
                shutil.copyfileobj(src, dst, 1 << 20)


def build(args):
    if subprocess.check_output(["zig", "version"], text=True).strip() != sdk.ZIG:
        raise ValueError(f"Use Zig {sdk.ZIG}")
    args.output.mkdir(parents=True, exist_ok=True)
    name = f"DinosaurPark-{args.target}.zip"
    target = args.output / name
    checksum = target.with_suffix(".zip.sha256")
    if target.exists() or checksum.exists():
        raise ValueError(f"Choose a new output directory. Refusing to overwrite {name}.")
    with tempfile.TemporaryDirectory(dir=args.output, prefix=".desktop-") as tmp:
        work = Path(tmp).resolve()
        install = work / "install"
        install.mkdir()
        resources = install / macos.RESOURCES if args.target == "macos" else install
        resources.mkdir(parents=True, exist_ok=True)
        content(args, resources)
        compiler = compile_game
        audio_info = ""
        if args.compact_audio:
            compiler = partial(compile_game, audio=vorbis.prepare(work, resources / "LICENSES.txt"))
            audio_info = f"Audio Ogg Vorbis ({vorbis.OGG}, {vorbis.VORBIS})\n"
        version = package_version((ROOT / "build.zig.zon").read_text())
        date = datetime.fromtimestamp(int(os.environ.get("SOURCE_DATE_EPOCH",
                                      datetime.now(timezone.utc).timestamp())), timezone.utc)
        if args.target == "macos":
            launcher = macos.build(args, work, install, version, compiler)
        elif args.target == "windows":
            launcher = windows.build(args, work, install, version, compiler)
        else:
            linux(args, work, install, compiler)
            launcher = "DinosaurPark.sh"
        (install / "BUILD.txt").write_text(
            f"Dinosaur Park\nVersion {version}\n{args.target} {date:%Y-%m-%d}\nZig {sdk.ZIG}\nSDL {sdk.SDL}\n"
            f"{audio_info}Keep these files together. Start {launcher}.\n", encoding="utf-8")
        candidate = work / name
        archive(install, candidate)
        check.inspect(candidate)
        (work / checksum.name).write_text(f"{sdk.digest(candidate)}  {name}\n", encoding="ascii")
        candidate.rename(target)
        (work / checksum.name).rename(checksum)
    print(target)


def checker(output):
    """Pack the same checks for a release machine without a source checkout."""
    with zipfile.ZipFile(output, "x") as kit:
        for module in ("check", "macos", "windows", "icons", "sdk"):
            name = "__main__.py" if module == "check" else module + ".py"
            entry = zipfile.ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            kit.writestr(entry, Path(__file__).with_name(module + ".py").read_bytes(),
                         compress_type=zipfile.ZIP_DEFLATED)
    print(f"{sdk.digest(output)}  {output.name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="target", required=True)
    verify = commands.add_parser("check", help="Verify an archive and optionally launch it")
    check.options(verify)
    kit = commands.add_parser("checker", help="Make a portable Python checker for a release machine")
    kit.add_argument("output", type=Path)
    release = argparse.ArgumentParser(add_help=False)
    for flag in ("models", "notices", "starter", "showcase", "output"):
        release.add_argument("--" + flag, type=Path, required=True)
    release.add_argument("--jobs", type=int, choices=(1, 2), default=2)
    release.add_argument("--compact-audio", action="store_true",
                         help="Package original recordings with a linked Vorbis decoder")
    commands.add_parser("linux", parents=[release], help="Build the x86-64 Linux Vulkan release")
    commands.add_parser("windows", parents=[release], help="Build the x86-64 Windows Vulkan release")
    commands.add_parser("macos", parents=[release], help="Build the universal macOS Metal app")
    args = parser.parse_args()
    if args.target == "check":
        check.run(args)
    elif args.target == "checker":
        checker(args.output)
    else:
        build(args)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.SubprocessError) as exc:
        sys.exit(f"desktop: {exc}")
