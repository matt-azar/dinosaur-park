#!/usr/bin/env python3
"""Shrink the dinosaurs' textures in a model pack for the browser edition.

    uv run --with numpy --with pillow python3 tools/web_pack.py models.dp web-models.dp

The browser game shrinks each of them to 1,024 pixels as it loads
(`Library.image` in src/presentation/models.zig). Done here with the same
arithmetic (`resize` in src/core/assets/png.zig), the pictures come out the
same to the byte, the pack stays under itch.io's 200 MB a file, and parks
open faster. The desktop pack keeps the full textures. tools/godot-web.sh
runs this.
"""
from concurrent.futures import ProcessPoolExecutor
import hashlib
import io
from pathlib import Path
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "data"))
from models import entries  # noqa: E402

LIMIT = 1024


def overlaps(size, new):
    """How much of each old pixel lies in each new one, in 1/`new` pixels."""
    out = np.zeros((new, size), np.int64)
    for i in range(new):
        for j in range(i * size // new, -(-(i + 1) * size // new)):
            out[i, j] = min((i + 1) * size, (j + 1) * new) - max(i * size, j * new)
    return out


def shrink(data):
    picture = Image.open(io.BytesIO(data))
    if picture.mode not in ("RGB", "RGBA"):
        raise ValueError(f"Unexpected picture mode {picture.mode}")
    width, height = picture.size
    longest = max(width, height)
    if longest <= LIMIT:
        return data
    new = [max(1, (side * LIMIT + longest // 2) // longest) for side in (width, height)]
    pixels = np.asarray(picture).astype(np.float64)
    # Whole numbers below 2^53 are exact in float64, which multiplies faster.
    across = overlaps(width, new[0]).astype(np.float64)
    down = overlaps(height, new[1]).astype(np.float64)
    total = np.einsum("yj,jxc->yxc", down, np.einsum("xi,jic->jxc", across, pixels, optimize=True), optimize=True)
    area = width * height
    small = ((total.astype(np.int64) + area // 2) // area).astype(np.uint8)
    out = io.BytesIO()
    Image.fromarray(small, picture.mode).save(out, "PNG", optimize=True)
    return out.getvalue()


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    files = [(name, bytes(data)) for name, data in entries(Path(sys.argv[1]).read_bytes())]
    raw = Path(sys.argv[1]).read_bytes()
    kinds = {}
    offset = 12
    for name, data in files:
        size, kind, _, _ = struct.unpack_from("<HBBI", raw, offset)
        kinds[name] = kind
        offset += 8 + size + len(data)
    picked = [i for i, (name, _) in enumerate(files) if name.startswith("assets/models/") and name.endswith(".png")]
    with ProcessPoolExecutor() as pool:
        for i, data in zip(picked, pool.map(shrink, [files[i][1] for i in picked])):
            files[i] = (files[i][0], data)
    out = bytearray(struct.pack("<8sI", b"DPASSET1", len(files)))
    for name, data in files:
        out += struct.pack("<HBBI", len(name), kinds[name], 0, len(data)) + name.encode("ascii") + data
    out += hashlib.sha256(out).digest()
    Path(sys.argv[2]).write_bytes(out)
    print(f"web_pack: {len(picked)} dinosaur textures, {len(raw) / 1e6:.1f} MB -> {len(out) / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
