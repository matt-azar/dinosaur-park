"""Fail incomplete desktop packages and exercise a trusted installed copy."""
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import shutil
import stat
import subprocess
import tempfile
import unicodedata
import zipfile

from sdk import digest
import windows


def save(path):
    if not 64 <= path.stat().st_size <= 128 << 20:
        raise ValueError(f"Invalid save size: {path}")
    raw = path.read_bytes()
    if raw[:8] != b"DPSAVE03" or hashlib.sha256(raw[:-32]).digest() != raw[-32:]:
        raise ValueError(f"A current, intact standalone save is required: {path}")


def names_checked(data):
    """Use one portable namespace, even when building for a different OS."""
    names = set()
    reserved = {"aux", "con", "prn", "nul", "conin$", "conout$"}
    reserved.update(kind + n for kind in ("com", "lpt") for n in "0123456789¹²³")
    for file in data.infolist():
        name = file.filename
        path = PurePosixPath(name)
        normalized = unicodedata.normalize("NFC", name).casefold()
        if (normalized in names or path.as_posix() != name or file.orig_filename != name
                or path.is_absolute() or not path.parts or not file.file_size
                or any(c in '<>:"|?*\\' or ord(c) < 32 for c in name)
                or not stat.S_ISREG(file.external_attr >> 16)):
            raise ValueError(f"Unsafe or duplicate member: {name!r}")
        for part in path.parts:
            if (part.endswith((" ", ".")) or
                    part.partition(".")[0].rstrip().casefold() in reserved):
                raise ValueError(f"Invalid path component: {name!r}")
        if path.suffix.lower() in (".gd", ".pck", ".godot", ".import"):
            raise ValueError(f"Unexpected project file: {name}")
        names.add(normalized)
    # No member can act as the directory of another, regardless of entry order.
    for name in names:
        if any(str(parent) in names for parent in PurePosixPath(name).parents):
            raise ValueError(f"Archive directory overlaps a file: {name}")


def inspect(archive, play=False, wine=False):
    """Check the closed ZIP itself, including case and mode bits."""
    with zipfile.ZipFile(archive, "r") as data:
        files = data.infolist()
        size = sum(file.file_size for file in files)
        if max(size, archive.stat().st_size) >= 1_000_000_000:
            raise ValueError("Desktop channel exceeds the 1 GB distribution budget")
        if size >= 900_000_000:
            print("Warning: less than 100 MB remains in the desktop channel budget.")
        names_checked(data)
        bad = data.testzip()
        if bad:
            raise ValueError(f"CRC failure in {bad}")
        names = set(data.namelist())
        expected = {"BUILD.txt", "LICENSES.txt", "credits.txt", "models.dp",
                    "starter.save", "showcase.save", "assets/dave/head.bin",
                    "assets/dave/words.bin", "assets/sounds/music_loop.wav",
                    "assets/sounds/music_menu.wav", "assets/speech/index.json"}
        expected.update(f"assets/staff/{row}.json" for row in
                        ("front", "grounds", "story", "trade", "works"))
        is_windows = "DinosaurPark.exe" in names
        if is_windows:
            expected.update(("DinosaurPark.exe", "SDL3.dll"))
            executables = ()
        else:
            expected.update(("DinosaurPark.sh", "DinosaurPark.x86_64", ".itch.toml",
                             "libSDL3.so.0", "pick_gpu.sh"))
            executables = ("DinosaurPark.sh", "DinosaurPark.x86_64")
        if missing := expected - names:
            raise ValueError(f"Missing files: {sorted(missing)}")
        if is_windows:
            windows.check_pe(data.read("DinosaurPark.exe"), True)
            windows.check_pe(data.read("SDL3.dll"), False)
            if b"MinGW-w64 runtime" not in data.read("LICENSES.txt"):
                raise ValueError("Missing MinGW notice")
        for exe in executables:
            if not data.getinfo(exe).external_attr >> 16 & 0o111:
                raise ValueError(f"Missing execute permission: {exe}")
        if b"Sam Lantinga" not in data.read("LICENSES.txt"):
            raise ValueError("Missing SDL license")
        index = json.loads(data.read("assets/speech/index.json"))
        clips = {f"assets/speech/{voice}/{key}.wav"
                 for key, line in index["lines"].items() for voice in line["voices"]}
        if not clips or clips - names:
            raise ValueError(f"Missing speech recordings: {sorted(clips - names)[:5]}")
        cues = [name for name in names if name.startswith("assets/sounds/") and name.endswith(".wav")]
        if len(cues) < 53:
            raise ValueError("Incomplete music and effects library")
        print(f"PASS {archive.name} | {len(cues)} cues, {len(clips)} voices, "
              f"{size:,} bytes installed, {archive.stat().st_size:,} bytes packed")
        if play or wine:
            launch(data, is_windows, wine)


def launch(data, is_windows, wine):
    """Run from a separate working directory with a disposable profile."""
    if wine and not is_windows:
        raise ValueError("--wine requires a Windows package")
    required = "Windows" if is_windows and not wine else "Linux"
    if platform.system() != required or platform.machine().lower() not in ("x86_64", "amd64"):
        raise ValueError(f"Launch this build on x86-64 {required}")
    with tempfile.TemporaryDirectory(prefix="park-qa-") as temp:
        root = Path(temp)
        install = root / "Dinosaur Park – QA"
        for item in data.infolist():
            path = install / item.filename
            path.parent.mkdir(exist_ok=True, parents=True)
            with data.open(item) as src, path.open("xb") as dest:
                shutil.copyfileobj(src, dest)
            path.chmod(item.external_attr >> 16 & 0o755)
        env = {k: v for k, v in os.environ.items()
               if not k.startswith("PARK_") and k not in ("LD_LIBRARY_PATH", "DINOPARK_GPU")}
        env.update(PARK_PROFILE=str(root / "Profile"), XDG_DATA_HOME=str(root / "data"),
                   XDG_CONFIG_HOME=str(root / "config"), XDG_CACHE_HOME=str(root / "cache"))
        launcher = [install / ("DinosaurPark.exe" if is_windows else "DinosaurPark.sh")]
        if wine:
            launcher.insert(0, "wine")
            env.update(HOME=str(root), WINEPREFIX=str(root / "windows"), WINEARCH="win64",
                       WINEDEBUG="-all", PARK_PROFILE=r"C:\Park Profile",
                       WINEDLLOVERRIDES="winemenubuilder.exe=d;mscoree=d;mshtml=d")
        try:
            exercise(launcher, install, root, env, wine)
        finally:
            if wine and (root / "windows").is_dir():
                subprocess.run(["wineserver", "-w"], env=env, timeout=30, check=True)


def exercise(launcher, install, root, env, wine):
    resumed = root / "Park after play.save"
    for args, proof in [
        (["--window-test", install / "starter.save", "--save", resumed], "PASS window"),
        (["--check", resumed], "PASS offscreen"),
        (["--check", install / "showcase.save"], "PASS offscreen"),
        (["--title-test"], "PASS title"),
    ]:
        if wine:
            args = ["Z:" + str(a).replace("/", "\\") if isinstance(a, Path) else a for a in args]
        result = subprocess.run([*launcher, *args], cwd=root, env=env, timeout=240,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        lines = result.stdout.decode("utf-8", "replace")
        print(lines, end="")
        if result.returncode or proof not in lines or "using stand-ins" in lines:
            raise ValueError(f"{args[0]} failed with status {result.returncode}")
        if args[0] == "--check" and " failed=0 " not in lines:
            raise ValueError("No complete model library in rendering check")
    save(resumed)


def verify(archive, play, wine):
    text = archive.with_suffix(".zip.sha256").read_text(encoding="ascii")
    if text.strip() != f"{digest(archive)}  {archive.name}":
        raise ValueError("Archive does not match its SHA-256 file")
    inspect(archive, play, wine)
