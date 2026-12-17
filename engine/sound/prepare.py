#!/usr/bin/env python3
"""Export the game's sound effects, music and speech for desktop builds.

Default output is 16-bit WAV prepared with libsndfile. The optional compact
bundle keeps original Ogg files for the build with the Xiph decoder.
"""
import argparse
import ctypes as c
from ctypes.util import find_library
import json
import os
from pathlib import Path
import shutil
import sys
import wave


class Info(c.Structure):
    _fields_ = [("frames", c.c_int64), ("samplerate", c.c_int),
                ("channels", c.c_int), ("format", c.c_int),
                ("sections", c.c_int), ("seekable", c.c_int)]


def library():
    name = find_library("sndfile")
    if not name:
        raise SystemExit("No libsndfile on this build machine")
    snd = c.CDLL(name)
    snd.sf_open.argtypes = [c.c_char_p, c.c_int, c.POINTER(Info)]
    snd.sf_open.restype = c.c_void_p
    snd.sf_readf_short.argtypes = [c.c_void_p, c.POINTER(c.c_int16), c.c_int64]
    snd.sf_readf_short.restype = c.c_int64
    snd.sf_close.argtypes = [c.c_void_p]
    return snd


def export(snd, source, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    info = Info()
    stream = snd.sf_open(os.fsencode(source), 0x10, c.byref(info))
    if not stream:
        raise ValueError(f"Cannot decode {source}")
    temp = dest.with_suffix(".partial")
    try:
        if (info.channels not in (1, 2) or not 8000 <= info.samplerate <= 96000
                or info.frames <= 0):
            raise ValueError(f"Unsupported format in {source}")
        buf = (c.c_int16 * (4096 * info.channels))()
        with wave.open(str(temp), "wb") as out:
            out.setparams((info.channels, 2, info.samplerate,
                           info.frames, "NONE", "not compressed"))
            left = info.frames
            while left:
                count = snd.sf_readf_short(stream, buf, min(4096, left))
                if count <= 0:
                    raise ValueError(f"Short recording in {source}")
                out.writeframesraw(c.string_at(buf, count * info.channels * 2))
                left -= count
        temp.replace(dest)
    finally:
        snd.sf_close(stream)
        temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="The game's assets directory")
    parser.add_argument("destination", type=Path, help="Standalone audio bundle")
    parser.add_argument("--without-speech", action="store_true",
                        help="Retain speech index and subtitles, skip voice recordings")
    parser.add_argument("--compact-audio", action="store_true",
                        help="Copy the original Vorbis recordings without transcoding")
    args = parser.parse_args()
    source, dest = args.source.resolve(), args.destination.resolve()
    if source.is_relative_to(dest) or dest.is_relative_to(source):
        parser.error("Choose a destination separate from the source tree")
    index = source / "speech" / "index.json"
    paths = sorted((source / "sounds").glob("*.ogg"))
    if not paths:
        parser.error(f"No sounds under {source}")
    if not args.without_speech:
        for key, line in json.loads(index.read_text(encoding="utf8"))["lines"].items():
            for voice in line["voices"]:
                for name in [key, voice]:
                    if not (name.isascii() and name.replace("_", "").isalnum()):
                        parser.error(f"Unexpected speech identifier {name!r}")
                paths.append(source / "speech" / voice / f"{key}.ogg")
    snd = None if args.compact_audio else library()
    total = 0
    for path in paths:
        out = dest / path.relative_to(source)
        if args.compact_audio:
            out.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, out)
        else:
            out = out.with_suffix(".wav")
            export(snd, path, out)
        total += out.stat().st_size
    (dest / "speech").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(index, dest / "speech" / "index.json")
    print(f"Exported {len(paths):,} recordings ({total:,} bytes) and speech index")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as exc:
        sys.exit(str(exc))
