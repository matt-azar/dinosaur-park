"""Build the x86-64 Windows GUI executable and the redistributable SDL DLL."""
from pathlib import Path
import re
import shutil
import struct
import subprocess

import icons
import sdk


def resources(work, version):
    (work / "park.ico").write_bytes(icons.ico())
    base, _, pre = version.partition("-")
    beta = pre.removeprefix("beta.") if pre.startswith("beta.") else ("0" if pre == "dev" else "")
    numbers = base.replace(".", ",") + "," + (beta or "65535")
    (work / "park.rc").write_text(f"""1 ICON "park.ico"
1 VERSIONINFO
FILEVERSION {numbers}
PRODUCTVERSION {numbers}
FILEOS 0x40004
FILETYPE 1
BEGIN
    BLOCK "StringFileInfo"
    BEGIN
        BLOCK "040904B0"
        BEGIN
            VALUE "FileDescription", "Dinosaur Park"
            VALUE "FileVersion", "{version}"
            VALUE "InternalName", "DinosaurPark"
            VALUE "OriginalFilename", "DinosaurPark.exe"
            VALUE "ProductName", "Dinosaur Park"
            VALUE "ProductVersion", "{version}"
        END
    END
    BLOCK "VarFileInfo"
    BEGIN
        VALUE "Translation", 0x409, 1200
    END
END
""", encoding="ascii")
    sdk.run("zig", "rc", "/fo", "park.res", "park.rc", cwd=work)
    return work / "park.res"


def check_pe(raw, game):
    """Check both files are native x64 and neither needs developer runtimes."""
    if len(raw) < 64 or raw[:2] != b"MZ":
        raise ValueError("Missing Windows executable header")
    pe, = struct.unpack_from("<I", raw, 60)
    if pe + 264 > len(raw) or raw[pe:pe+6] != b"PE\0\0\x64\x86":
        raise ValueError("Expected x86-64 Windows executable")
    count, = struct.unpack_from("<H", raw, pe + 6)
    header, flags, magic = struct.unpack_from("<HHH", raw, pe + 20)
    subsystem, = struct.unpack_from("<H", raw, pe + 24 + 68)
    if magic != 0x20B or bool(flags & 0x2000) == game or (game and subsystem != 2):
        raise ValueError("Expected a 64-bit GUI application and SDL DLL")
    sections = pe + 24 + header
    if not 1 <= count <= 96 or sections + 40 * count > len(raw):
        raise ValueError("Invalid Windows section count")

    def offset(address):
        for i in range(count):
            rva, size, file = struct.unpack_from("<III", raw, sections + i * 40 + 12)
            if rva <= address < rva + size and file + size <= len(raw):
                return file + (address - rva)
        raise ValueError("Invalid Windows import address")

    imports, size, resources_rva = struct.unpack_from("<III", raw, pe + 24 + 120)
    if game and (not resources_rva or "Dinosaur Park".encode("utf-16-le") not in raw):
        raise ValueError("Missing Windows icon or product details")
    start = offset(imports)
    if size < 20 or start + size > len(raw):
        raise ValueError("Invalid Windows import list")
    needed = set()
    for i in range(start, start + size - 19, 20):
        name, = struct.unpack_from("<I", raw, i + 12)
        if not name:
            break
        pos = offset(name)
        needed.add(raw[pos:raw.index(b"\0", pos, pos+128)].decode("ascii").lower())
    allowed = {"advapi32.dll", "gdi32.dll", "imm32.dll", "kernel32.dll", "msvcrt.dll",
               "ntdll.dll", "ole32.dll", "oleaut32.dll", "setupapi.dll", "shell32.dll",
               "user32.dll", "version.dll", "winmm.dll"}
    if game:
        allowed.add("sdl3.dll")
        if "sdl3.dll" not in needed:
            raise ValueError("Missing Windows SDL import")
    extra = {name for name in needed - allowed if not name.startswith("api-ms-win-crt-")}
    if extra or "kernel32.dll" not in needed:
        raise ValueError(f"Unexpected Windows dependencies: {needed}")


def build(args, work, install, version, compile_game):
    archive = sdk.fetch(sdk.RELEASE + f"SDL3-devel-{sdk.SDL}-mingw.tar.gz",
                        "ae41d22d9ce52214e9d691415caaa1205d9e3eedd0a903a87b0202dba73975c0")
    sdk.untar(archive, work)
    prefix = work / f"SDL3-{sdk.SDL}/x86_64-w64-mingw32"
    dll = install / "SDL3.dll"
    shutil.copyfile(prefix / "bin/SDL3.dll", dll)
    exe = install / "DinosaurPark.exe"
    compile_game("x86_64-windows-gnu", prefix / "include", work / "windows", exe,
                 args.jobs, prefix / "lib/libSDL3.dll.a", resources(work, version),
                 "--subsystem", "windows")
    env = subprocess.check_output(["zig", "env"], text=True)
    match = re.search(r'\.lib_dir\s*=\s*"([^"]+)"', env)
    if not match:
        raise ValueError("Cannot locate MinGW notices in the Zig distribution")
    with (install / "LICENSES.txt").open("ab") as dest:
        dest.write(b"\n\n## MinGW-w64 runtime\n\n")
        dest.write((Path(match[1]) / "libc/mingw/COPYING").read_bytes())
    return exe.name
