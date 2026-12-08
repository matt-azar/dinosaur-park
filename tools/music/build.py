#!/usr/bin/env python3
"""Renders the menu music from its Riff song into assets/sounds/music_menu.ogg.

    python tools/music/build.py

Needs `riff` (the song editor that wrote uncharted_shores.riff.json; open the
file in it to change the music) and `ffmpeg`. The song is 48 bars that lead
back into their own first bar. To make the loop seamless it is rendered twice
through and the second pass is kept: that pass begins with the echoes of the
first one's last bar, exactly as it will when the game loops it.
"""
import json, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SONG = os.path.join(HERE, "uncharted_shores.riff.json")
OUT = os.path.join(HERE, "..", "..", "assets", "sounds", "music_menu.ogg")
RATE = 44100


def main():
    song = json.load(open(SONG))
    bars = song["bars"]
    for track in song["tracks"]:
        track["clips"] += [dict(c, bar=c["bar"] + bars) for c in track["clips"]]
    song["bars"] = bars * 2
    samples = round(bars * song["beatsPerBar"] * 60 / song["tempo"] * RATE)
    with tempfile.TemporaryDirectory() as tmp:
        twice = os.path.join(tmp, "twice.riff.json")
        wav = os.path.join(tmp, "twice.wav")
        json.dump(song, open(twice, "w"))
        subprocess.run(["riff", "render", twice, wav], check=True)
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", wav, "-af",
            "atrim=start_sample=%d:end_sample=%d,asetpts=PTS-STARTPTS" % (samples, samples * 2),
            "-ar", str(RATE), "-c:a", "libvorbis", "-q:a", "3",
            "-map_metadata", "-1", "-fflags", "+bitexact", OUT], check=True)
    print("music_menu.ogg: %.2f s, %d kB" % (samples / RATE, os.path.getsize(OUT) // 1024))


if __name__ == "__main__":
    sys.exit(main())
