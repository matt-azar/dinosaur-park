"""Pinned, user-local SDL SDKs. No package manager or administrator access."""
import hashlib
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tarfile
import tempfile


SDL = "3.4.22"
ZIG = "0.17.1"
LINUX = "x86_64-linux-gnu.2.31"
RELEASE = f"https://github.com/libsdl-org/SDL/releases/download/release-{SDL}/"
CACHE = Path(os.environ.get("PARK_BUILD_DIR", Path(os.environ.get(
    "XDG_CACHE_HOME", Path.home() / ".cache")) / "dinopark/engine")).resolve() / "desktop"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def fetch(url, checksum):
    """Use only a pinned release. A matching cached download works offline."""
    cache = CACHE / "downloads"
    cache.mkdir(parents=True, exist_ok=True)
    archive = cache / url.rsplit("/", 1)[-1]
    if archive.exists() and digest(archive) == checksum:
        return archive
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        partial = Path(tmp) / "download"
        run("curl", "--proto", "=https", "--fail", "--location", "--show-error",
            "--silent", "--retry", "2", "--connect-timeout", "15", "--max-time",
            "180", "--output", partial, url)
        if digest(partial) != checksum:
            raise ValueError(f"Checksum mismatch for {archive.name}")
        partial.replace(archive)
    return archive


def untar(archive, destination):
    with tarfile.open(archive, "r:gz") as f:
        f.extractall(destination, filter="data")


def linux_sdl(jobs):
    """Avoid binding the game to the build machine's glibc or SDL install."""
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        raise ValueError("Build the Linux channel on an x86-64 Linux host")
    archive = fetch(RELEASE + f"SDL3-{SDL}.tar.gz",
                    "60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427")
    options = ["-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_INSTALL_LIBDIR=lib"]
    enabled = "SHARED VULKAN X11 WAYLAND ALSA PULSEAUDIO"
    disabled = ("STATIC TESTS TEST_LIBRARY EXAMPLES INSTALL_DOCS KMSDRM LIBUDEV "
                "HIDAPI HAPTIC CAMERA SENSOR JOYSTICK OPENGL OPENGLES RENDER")
    options += [f"-DSDL_{x}=ON" for x in enabled.split()]
    options += [f"-DSDL_{x}=OFF" for x in disabled.split()]
    key = hashlib.sha256(" ".join(options).encode()).hexdigest()[:10]
    sdk = CACHE / f"SDL-{SDL}-{LINUX}-{ZIG}-{key}"
    if sdk.exists():
        return sdk
    with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
        work = Path(tmp)
        untar(archive, work)
        source = work / f"SDL3-{SDL}"
        build, prefix = work / "build", work / "sdk"
        # Resolve target libc headers before distribution-specific display,
        # input and sound headers. The latter are loaded dynamically at runtime.
        includes = "-idirafter /usr/include -idirafter /usr/include/x86_64-linux-gnu"
        env = dict(os.environ, CC=f"zig cc -target {LINUX} {includes}",
                   CXX=f"zig c++ -target {LINUX} {includes}")
        run("cmake", "-S", source, "-B", build, f"-DCMAKE_INSTALL_PREFIX={prefix}",
            *options, env=env)
        config = next(build.rglob("SDL_build_config.h")).read_text()
        for feature in ("VIDEO_DRIVER_X11_DYNAMIC", "VIDEO_DRIVER_WAYLAND_DYNAMIC",
                        "AUDIO_DRIVER_ALSA_DYNAMIC", "AUDIO_DRIVER_PULSEAUDIO_DYNAMIC",
                        "GPU_VULKAN"):
            if not re.search(rf"^#define SDL_{feature} ", config, re.M):
                raise ValueError(f"Missing SDL {feature} support. Check development headers.")
        run("cmake", "--build", build, "--parallel", str(jobs))
        run("cmake", "--install", build, "--strip")
        shutil.copyfile(source / "LICENSE.txt", prefix / "LICENSE.txt")
        check_elf(prefix / "lib/libSDL3.so.0", game=False)
        prefix.rename(sdk)
    return sdk


def check_elf(path, game):
    dynamic = subprocess.check_output(["readelf", "-dW", path], text=True,
                                      env=dict(os.environ, LC_ALL="C"))
    needed = set(re.findall(r"\(NEEDED\).*?\[(.*?)\]", dynamic))
    allowed = {"libm.so.6", "libc.so.6", "libpthread.so.0", "libdl.so.2",
               "ld-linux-x86-64.so.2", "librt.so.1"}
    if game:
        allowed.add("libSDL3.so.0")
        if "libSDL3.so.0" not in needed or "[$ORIGIN]" not in dynamic:
            raise ValueError("Missing executable-relative SDL dependency")
    if needed - allowed:
        raise ValueError(f"Unexpected Linux dependencies for {path.name}: {needed - allowed}")
    symbols = subprocess.check_output(["readelf", "--version-info", path], text=True)
    versions = [tuple(map(int, v.split("."))) for v in re.findall(r"GLIBC_([0-9.]+)", symbols)]
    if not versions or max(versions) > (2, 31):
        raise ValueError(f"{path.name} must work on glibc 2.31")


def notices(front):
    """Add the exact third-party terms from the release used to build SDL."""
    source = fetch(RELEASE + f"SDL3-{SDL}.tar.gz",
                   "60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427")
    with tarfile.open(source, "r:gz") as archive, front.open("ab") as output:
        output.write(f"\n\n## SDL {SDL}\n\n".encode())
        for name in ("LICENSE.txt", "src/video/yuv2rgb/LICENSE", "src/hidapi/LICENSE-bsd.txt",
                     "src/events/imKStoUCS.c", "src/video/x11/edid.h",
                     "src/filesystem/unix/SDL_sysfilesystem.c", "src/video/stb_image.h",
                     "src/video/khronos/KHR/khrplatform.h"):
            raw = archive.extractfile(f"SDL3-{SDL}/{name}").read()
            if name.endswith((".c", ".h")):
                marker = raw.index(b"Permission is hereby granted")
                raw = raw[raw.rindex(b"/*", 0, marker):raw.index(b"*/", marker) + 2]
            output.write(f"\nSDL/{name}\n\n".encode() + raw.strip() + b"\n")
