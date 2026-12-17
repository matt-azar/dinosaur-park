#!/usr/bin/env python3
"""Optional offline triangle ordering for tools/models.sh and tools/view.sh.

Point PARK_MESHOPT_SRC at the src directory of
https://github.com/zeux/meshoptimizer/tree/67a14bf4845963b35b67f857234ab3baf62260d9
and make c++ available on the build host. meshoptimizer is copyright 2016-2026
Arseny Kapoulkine, MIT license (see meshoptimizer.h). Only the reordered art
goes into the game. Neither the compiler nor the library ships in the pack.
"""
import argparse
from collections import Counter
import ctypes as c
import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "data"))
import models

SOURCES = {
    "meshoptimizer.h": "ea0d98f121873cd0cf453a6adb2dcb6440198ccf05778d62bf937a046b6e7c7e",
    "vcacheoptimizer.cpp": "618429ef4db8ab9b16fde4e73dcf425d89452acbf103085478bc8b1761fa6689",
    "indexanalyzer.cpp": "bff37aecb10cefa33f3f6a217413c6ac98899c23e6de5282420c60e6baf786ec",
}


def sources(directory):
    result = {}
    for name, digest in SOURCES.items():
        path = directory / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Missing meshoptimizer source {path}")
        result[name] = path.read_bytes()
        if hashlib.sha256(result[name]).hexdigest() != digest:
            raise ValueError(f"Unexpected meshoptimizer version at {path}")
    return result


def cache_key():
    # The script includes the source pins. Also invalidate the viewer cache
    # when artists change a mesh, a texture, a reference or the credits.
    key = hashlib.sha256(Path(__file__).read_bytes())
    key.update(models.notices())
    paths = [models.HERE / "models.py", models.HERE / "game.json", models.ROOT / "tools/models.sh"]
    for folder in ("models", "people", "standalone"):
        paths.extend(sorted(p for p in (models.ASSETS / folder).rglob("*")
                            if p.suffix in (".glb", ".png", ".json", ".md")))
    for path in paths:
        key.update(path.relative_to(models.ROOT).as_posix().encode())
        content = models.source(path) if models.ASSETS in path.parents else path.read_bytes()
        key.update(hashlib.sha256(content).digest())
    return key.hexdigest()


class Statistics(c.Structure):
    _fields_ = [("transformed", c.c_uint), ("warps", c.c_uint),
                ("acmr", c.c_float), ("atvr", c.c_float)]


def compile_library(files, work):
    # Compile a private copy of the verified bytes, including the local header.
    for name, data in files.items():
        (work / name).write_bytes(data)
    subprocess.run(["c++", "-O2", "-std=c++11", "-shared", "-fPIC", "vcacheoptimizer.cpp",
                    "indexanalyzer.cpp", "-o", "cache.so"], cwd=work, check=True)
    lib = c.CDLL(str(work / "cache.so"))
    indices = c.POINTER(c.c_uint)
    lib.meshopt_optimizeVertexCache.argtypes = [indices, indices, c.c_size_t, c.c_size_t]
    lib.meshopt_optimizeVertexCache.restype = None
    lib.meshopt_analyzeVertexCache.argtypes = [indices, c.c_size_t, c.c_size_t, c.c_uint, c.c_uint, c.c_uint]
    lib.meshopt_analyzeVertexCache.restype = Statistics
    return lib


def reorder(lib, meta, binary, totals):
    parts = meta["meshes"][0]["primitives"]
    accessors, views = meta["accessors"], meta["bufferViews"]
    for part in parts:
        # Alpha surfaces can depend on draw order. The tree reducer also
        # depends on the artist's original order of cutout branch cards.
        mat = meta["materials"][part["material"]] if "material" in part else {}
        if (mat.get("alphaMode", "OPAQUE") != "OPAQUE" or part.get("mode", 4) != 4
                or "indices" not in part):
            continue
        acc = accessors[part["indices"]]
        code = {5123: "H", 5125: "I"}.get(acc["componentType"])
        if not code or "sparse" in acc or acc.get("byteOffset", 0) or acc["type"] != "SCALAR":
            continue
        count = acc["count"]
        vertices = accessors[part["attributes"]["POSITION"]]["count"]
        view = views[acc["bufferView"]]
        start = view.get("byteOffset", 0)
        end = start + view["byteLength"]
        # Match the maximum decoded sizes in src/core/assets/glb.zig.
        if (not 0 < count <= 6 * 262144 or count % 3 or not 0 < vertices <= 262144
                or start < 0 or end > len(binary)):
            raise ValueError("Invalid index or vertex bounds")
        # Only dedicated, tightly packed index buffers are eligible.
        if (view.get("buffer", 0) or "byteStride" in view or end - start != count * struct.calcsize(code)
                or sum(p.get("indices") == part["indices"] for p in parts) != 1
                or sum(a.get("bufferView") == acc["bufferView"] for a in accessors) != 1
                or any(v is not view and v.get("byteOffset", 0) < end
                       and v.get("byteOffset", 0) + v["byteLength"] > start for v in views)):
            continue
        fmt = f"<{count}{code}"
        original = binary[start:end]
        values = struct.unpack(fmt, original)
        if max(values) >= vertices:
            raise ValueError("Out-of-range vertex index")
        array = c.c_uint * count
        src, dst = array(*values), array()
        lib.meshopt_optimizeVertexCache(dst, src, count, vertices)

        def cost(indices, size):
            return lib.meshopt_analyzeVertexCache(indices, count, vertices, size, 0, 0).transformed

        old16, old32 = cost(src, 16), cost(src, 32)
        new16, new32 = cost(dst, 16), cost(dst, 32)
        if new16 < old16 and new32 <= old32:
            candidate = struct.pack(fmt, *dst)
            # Keep the exact oriented triangles, including repeated faces.
            tri = "<3" + code
            if sorted(struct.iter_unpack(tri, original)) != sorted(struct.iter_unpack(tri, candidate)):
                raise ValueError("Triangle order changed winding or topology")
            original[:] = candidate
            totals["accepted"] += 1
        else:
            new16, new32 = old16, old32
        totals.update(eligible=1, old16=old16, new16=new16, old32=old32, new32=new32)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--cache-key", action="store_true")
    group.add_argument("--stage", type=Path, help="new private staging directory")
    args = parser.parse_args()
    files = sources(args.source)
    if args.cache_key:
        print(cache_key())
        return
    totals = Counter()
    with tempfile.TemporaryDirectory() as tmp:
        lib = compile_library(files, Path(tmp))
        models.stage(args.stage)
        for path in sorted(args.stage.rglob("*.glb")):
            blob = bytearray(path.read_bytes())
            meta, binary = models.glb(blob)
            before = totals["accepted"]
            reorder(lib, meta, binary, totals)
            if totals["accepted"] > before:
                path.write_bytes(blob)
    print("meshoptimizer {accepted}/{eligible} opaque primitives reordered. "
          "Simulated vertex transforms at 16 entries {old16} -> {new16}, "
          "32 entries {old32} -> {new32}".format_map(totals))


if __name__ == "__main__":
    main()
