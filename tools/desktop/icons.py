"""Use the desktop's original Start artwork as the app icon on both systems."""
from pathlib import Path
import struct
import subprocess


ART = Path(__file__).resolve().parents[2] / "src/viewer/office_icons.svg"


def png(size):
    return subprocess.check_output(["rsvg-convert", "--export-id", "start",
                                    "-w", str(size), "-h", str(size), ART])


def ico():
    images = [(size, png(size)) for size in (16, 24, 32, 48, 64, 128, 256)]
    header = bytearray(struct.pack("<HHH", 0, 1, len(images)))
    offset = 6 + 16 * len(images)
    for size, image in images:
        header += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32,
                              len(image), offset)
        offset += len(image)
    return bytes(header) + b"".join(image for _, image in images)


def icns():
    elements = bytearray()
    for kind, size in zip((b"icp4", b"icp5", b"icp6", b"ic07", b"ic08", b"ic09", b"ic10"),
                          (16, 32, 64, 128, 256, 512, 1024), strict=True):
        image = png(size)
        elements += struct.pack(">4sI", kind, 8 + len(image)) + image
    return struct.pack(">4sI", b"icns", 8 + len(elements)) + bytes(elements)
