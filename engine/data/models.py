#!/usr/bin/env python3
"""Prepare or inspect a standalone embedded model collection.

    python3 engine/data/models.py rebuild [--output DIRECTORY] [--check]
    python3 engine/data/models.py unpack engine/data/rooms.dpz /tmp/rooms
    python3 engine/data/models.py pack /tmp/rooms /tmp/rooms.dpz --park /path/to/park

Use a new output path. Keep the top-level namespace such as art or wildlife
when exporting new GLB models and their textures. The running game does not
need this script, Python or the original artist files.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zlib


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ASSETS = ROOT / "assets"
ART = ASSETS / "standalone"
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



def source(path):
    """A declared regular file in the source tree. Reject links, even in parents."""
    path = Path(os.path.normpath(path))
    relative = path.relative_to(ASSETS)
    current = ASSETS
    for component in relative.parts:
        if current.is_symlink():
            raise ValueError(f"Unexpected symlink {current}")
        current /= component
    if current.is_symlink() or not current.is_file() or not 0 < current.stat().st_size <= 128 << 20:
        raise ValueError(f"Missing or invalid art source {current}")
    return current.read_bytes()


def glb(blob):
    """Read the same two chunks the viewer expects, retaining all mesh bytes."""
    magic, version, size, length, kind = struct.unpack_from("<4sIII4s", blob)
    if (magic, version, size, kind) != (b"glTF", 2, len(blob), b"JSON") or length > 256 << 10:
        raise ValueError("Expected a glTF 2.0 binary model")
    meta = json.loads(blob[20:20 + length])
    size, kind = struct.unpack_from("<I4s", blob, 20 + length)
    data = memoryview(blob)[28 + length:]
    if (kind != b"BIN\0" or len(data) != size or size % 4 or length % 4
            or meta["asset"]["version"] != "2.0" or not meta["meshes"]
            or not size - 3 <= meta["buffers"][0]["byteLength"] <= size):
        raise ValueError("Malformed GLB mesh")
    return meta, data


def encode(meta, binary):
    header = json.dumps(meta, separators=(",", ":"), allow_nan=False).encode()
    header += b" " * (-len(header) % 4)
    return (struct.pack("<4sIII4s", b"glTF", 2, 28 + len(header) + len(binary), len(header), b"JSON")
            + header + struct.pack("<I4s", len(binary), b"BIN\0") + binary)


def add_model(files, directory, path):
    """Resolve shared maps to viewer-local paths. Keep geometry, weights and UVs intact."""
    name = f"{directory}/{path.name}"
    if name in files:
        raise ValueError(f"Duplicate model {name}")
    blob = source(path)
    meta, binary = glb(blob)
    changed = False

    def image(item, key, logical=None):
        nonlocal changed
        uri = item[key]
        if not re.fullmatch(r"(?:\.\./shared/|\.\./\.\./people/)?[A-Za-z0-9_-]+\.png", uri):
            raise ValueError(f"Unexpected texture reference {uri!r} in {name}")
        data = source(path.parent / uri)
        if not data.startswith(b"\x89PNG\r\n\x1a\n") or not data.endswith(b"IEND\xaeB\x60\x82"):
            raise ValueError(f"Invalid PNG {uri} for {name}")
        local = logical or Path(uri).name
        if uri != local:
            item[key] = local
            changed = True
        dest = f"{directory}/{local}"
        if files.setdefault(dest, data) != data:
            raise ValueError(f"Conflicting textures for {dest}")

    for item in meta.get("images", []):
        image(item, "uri")
    for mat in meta.get("materials", []):
        extra = mat.get("extras", {})
        if "skin_mask" in extra:
            image(extra, "skin_mask", f"{path.stem}_mask.png")
            image(extra, "palette")
    if directory == "outpost":
        # The supply crate shares the cabin mesh and paint. Outdoors it has
        # the slightly rougher finish used by the rescue-site props.
        mat, = meta["materials"]
        mat.pop("extras", None)
        mat["pbrMetallicRoughness"]["roughnessFactor"] = 0.9
        changed = True
    files[name] = encode(meta, binary) if changed else blob
    return meta


def embedded():
    """Compile the four independent viewer collections from editable art."""
    inputs = json.loads(source(ART / "embedded.json"))
    for folder, directory in (("camp", "camp"), ("outpost", "outpost"), ("rooms", "art"),
                              ("wildlife", "wildlife")):
        files = {}
        if folder == "outpost":
            add_model(files, directory, ART / "rooms/supply_crate.glb")
        else:
            for key in inputs[folder]:
                if not re.fullmatch("[a-z0-9_]+", key):
                    raise ValueError(f"Invalid {folder} mesh name {key!r}")
                add_model(files, directory, ART / folder / (key + ".glb"))
        yield folder, files


def compress(files):
    """DPASSET1 in memory, so regenerating the inputs to park needs no prior executable."""
    raw = bytearray(struct.pack("<8sI", b"DPASSET1", len(files)))
    for path, data in sorted(files.items()):
        name = path.encode("ascii")
        kind = {".glb": 2, ".png": 3}[Path(path).suffix]
        raw += struct.pack("<HBBI", len(name), kind, 0, len(data))
        raw += name
        raw += data
    raw += hashlib.sha256(raw).digest()
    if len(raw) > MAX_SIZE:
        raise ValueError("Embedded pack too large")
    list(entries(raw))  # Apply the same limits as unpack before writing.
    return struct.pack("<I", len(raw)) + zlib.compress(raw, 9)


def rebuild(output, check):
    import targets
    products = {f"{name}.dpz": compress(files) for name, files in embedded()}
    products["targets.dpt"] = targets.build()
    if not check:
        output.mkdir(parents=True, exist_ok=True)
    for name, data in products.items():
        dest = output / name
        if not dest.is_file() or dest.read_bytes() != data:
            if check:
                raise ValueError(f"{dest} needs rebuilding")
            with tempfile.TemporaryDirectory(dir=output) as tmp:
                updated = Path(tmp, name)
                updated.write_bytes(data)
                os.replace(updated, dest)
        print(f"{name} {len(data):,} bytes {hashlib.sha256(data).hexdigest()}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="operation", required=True)
    for op in ("pack", "unpack"):
        cmd = commands.add_parser(op)
        cmd.add_argument("source", type=Path)
        cmd.add_argument("target", type=Path)
        if op == "pack":
            cmd.add_argument("--park", default="park")
    cmd = commands.add_parser("rebuild", help="regenerate all embedded art and hit meshes")
    cmd.add_argument("--output", type=Path, default=HERE)
    cmd.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.operation == "pack":
        pack(args.source, args.target, args.park)
    elif args.operation == "unpack":
        unpack(args.source, args.target)
    else:
        rebuild(args.output, args.check)


if __name__ == "__main__":
    try:
        main()
    except (OSError, KeyError, ValueError, struct.error, subprocess.CalledProcessError) as exc:
        raise SystemExit(f"Art build failed: {exc}") from exc
