"""Pinned Xiph sources for --compact-audio. No decoder SDK on the host or player."""
from pathlib import Path
import tarfile

import sdk

# SHA-256 values from https://www.xiph.org/downloads/
OGG = "libogg-1.3.6"
VORBIS = "libvorbis-1.3.7"
ARCHIVES = (
    ("ogg", OGG, "5c8253428e181840cd20d41f3ca16557a9cc04bad4a3d04cce84808677fa1061"),
    ("vorbis", VORBIS, "b33cc4934322bcbf6efcbacf49e3ca01aadbea4114ec9589d1b1e9d20f72954b"),
)
# Source lists in src/Makefile.am and lib/Makefile.am. No command-line
# programs, host configuration tests or additional shared libraries.
OGG_UNITS = "framing bitwise"
VORBIS_UNITS = ("mdct smallft block envelope window lsp lpc analysis synthesis psy info "
                "floor1 floor0 res0 mapping0 registry codebook sharedbook lookup bitrate vorbisfile")


def prepare(work, licenses):
    for project, name, checksum in ARCHIVES:
        archive = sdk.fetch(f"https://downloads.xiph.org/releases/{project}/{name}.tar.xz", checksum)
        with tarfile.open(archive, "r:xz") as bundle:
            bundle.extractall(work, filter="data")

    ogg = work / OGG
    vorbis = work / VORBIS
    with licenses.open("ab") as out:
        for path in (ogg, vorbis):
            out.write(f"\n\n## {path.name}\n\n".encode() + (path / "COPYING").read_bytes())
        out.write(b"\n\nlibvorbis/lib/lpc.c\n\n")
        out.write((vorbis / "lib/lpc.c").read_bytes().split(b"#include", 1)[0])

    # Generate the same config as libogg uses on a C99 target with stdint.h.
    header = ogg / "include/ogg/config_types.h"
    config = header.with_suffix(".h.in").read_text(encoding="ascii")
    for include in ("STDINT", "INTTYPES", "SYS_TYPES"):
        config = config.replace(f"@INCLUDE_{include}_H@", "1" if include == "STDINT" else "0")
    for size in (16, 32, 64):
        for prefix in ("", "u"):
            config = config.replace(f"@{prefix.upper()}SIZE{size}@", f"{prefix}int{size}_t")
    header.write_text(config, encoding="ascii")

    return ["-I", ogg / "include", "-I", vorbis / "include", "-I", vorbis / "lib",
            "-lm", "-cflags", "-fno-fast-math", "-ffp-contract=off", "--",
            Path(__file__).resolve().parents[1] / "sound/park_vorbis.c",
            *(ogg / "src" / f"{name}.c" for name in OGG_UNITS.split()),
            *(vorbis / "lib" / f"{name}.c" for name in VORBIS_UNITS.split())]
