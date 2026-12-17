#!/usr/bin/env python3
"""Prepare or inspect a standalone embedded model collection.

    python3 engine/data/models.py unpack engine/data/rooms.dpz /tmp/rooms
    python3 engine/data/models.py pack /tmp/rooms /tmp/rooms.dpz --park /path/to/park

Use a new output path. Keep the top-level namespace such as art or wildlife
when exporting new GLB models and their textures. The running game does not
need this script, Python or the original artist files.
"""
import argparse
import hashlib
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zlib


MAX_SIZE = 512 << 20


def entries(raw):
    if raw[:8] != b"DPASSET1" or hashlib.sha256(raw[:-32]).digest() != raw[-32:]:
        raise ValueError("Invalid asset bundle or checksum")
    count, = struct.unpack_from("<I", raw, 8)
    if not 0 < count <= 65535:
        raise ValueError("Invalid file count")
    offset = 12
    seen = set()
    for _ in range(count):
        size, _, flags, length = struct.unpack_from("<HBBI", raw, offset)
        offset += 8
        name = raw[offset:offset + size].decode("ascii")
        offset += size
        parts = name.split("/")
        if (flags or not 0 < size <= 512 or not 0 < length <= 128 << 20
                or offset + length > len(raw) - 32 or name.lower() in seen
                or any(not re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9_.-]{0,254}", p)
                       or p.endswith(".") for p in parts)):
            raise ValueError(f"Invalid asset entry {name!r}")
        seen.add(name.lower())
        yield name, memoryview(raw)[offset:offset + length]
        offset += length
    if offset != len(raw) - 32:
        raise ValueError("Unexpected trailing bytes")


def unpack(source, target):
    data = source.read_bytes()
    size, = struct.unpack_from("<I", data)
    if size > MAX_SIZE:
        raise ValueError("Bundle too large")
    decoder = zlib.decompressobj()
    raw = decoder.decompress(data[4:], size + 1)
    if not decoder.eof or decoder.unused_data or len(raw) != size:
        raise ValueError("Invalid compressed bundle")
    files = list(entries(raw))
    target.mkdir()
    for name, contents in files:
        path = target / name
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as out:
            out.write(contents)


def pack(source, target, park):
    names = []
    for f in source.rglob("*"):
        if f.is_symlink():
            raise ValueError(f"Symlink in asset tree {f}")
        if f.is_file():
            names.append(f.relative_to(source).as_posix())
    with tempfile.TemporaryDirectory() as tmp:
        bundle = Path(tmp, "models.dp")
        subprocess.run([park, "pack", bundle, source, *sorted(names)], check=True)
        raw = bundle.read_bytes()
    with target.open("xb") as out:
        out.write(struct.pack("<I", len(raw)))
        out.write(zlib.compress(raw, level=9))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=["pack", "unpack"])
    parser.add_argument("source", type=Path)
    parser.add_argument("target", type=Path)
    parser.add_argument("--park", default="park")
    args = parser.parse_args()
    if args.operation == "pack":
        pack(args.source, args.target, args.park)
    else:
        unpack(args.source, args.target)
